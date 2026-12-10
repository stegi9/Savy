import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:logger/logger.dart';

import 'package:savy_frontend/core/services/ai_settings_service.dart';
import 'package:savy_frontend/core/services/bank_settings_service.dart';
import 'package:savy_frontend/features/accounts/data/models/account_model.dart';
import 'package:savy_frontend/core/services/storage_helper.dart';
import 'package:savy_frontend/core/utils/periodi.dart';

/// Centralized API client for all backend communication
class ApiClient {
  /// Percorsi le cui richieste possono usare l'intelligenza artificiale.
  /// Solo a questi viene allegata la chiave dell'utente: non ha senso, e non
  /// sarebbe prudente, spedirla anche alle chiamate che non la useranno.
  static const _aiPaths = {
    '/chat',
    '/transactions/',
    '/transactions',
    // L'analisi dell'estratto conto usa il modello dell'utente per
    // riconoscere le colonne, leggere i PDF e proporre le categorie.
    '/transactions/import/analyze',
    // I movimenti scaricati dalla banca si categorizzano come quelli di un
    // estratto conto.
    '/bank/sync',
  };

  final Dio _dio;
  final FlutterSecureStorage _storage;
  final AiSettingsService _aiSettings;
  final BankSettingsService _bankSettings;

  /// Invocata quando la sessione non è più recuperabile.
  ///
  /// Cancellare le credenziali non basta: senza avvisare chi tiene lo stato
  /// di autenticazione, l'app continua a credersi connessa, il router non
  /// riporta al login e l'utente resta su una schermata che dà errore a
  /// ogni richiesta.
  final void Function()? onSessionExpired;
  final Logger _logger = Logger(
    printer: PrettyPrinter(
      methodCount: 0,
      errorMethodCount: 5,
      lineLength: 50,
      colors: true,
      printEmojis: true,
    ),
  );

  ApiClient({
    required String baseUrl,
    FlutterSecureStorage? storage,
    AiSettingsService? aiSettings,
    BankSettingsService? bankSettings,
    this.onSessionExpired,
  })  : _storage = storage ?? StorageHelper.instance,
        _aiSettings = aiSettings ?? AiSettingsService(),
        _bankSettings = bankSettings ?? BankSettingsService(),
        _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          // Il servizio gratuito di Render si ferma dopo un quarto d'ora di
          // inattività e il primo che apre l'app aspetta il riavvio: con
          // dieci secondi ogni prima richiesta della giornata falliva, e
          // l'app diceva di non essere connessa mentre il server stava
          // solo tornando su.
          connectTimeout: const Duration(seconds: 20),
          receiveTimeout: const Duration(seconds: 70),
          headers: {
            'Content-Type': 'application/json',
            'Accept': 'application/json',
          },
        )) {
    _setupInterceptors();
  }

  String get baseUrl => _dio.options.baseUrl;

  Future<Response> get(String path,
      {Map<String, dynamic>? queryParameters}) async {
    return _dio.get(path, queryParameters: queryParameters);
  }

  Future<Response> post(String path,
      {Object? data, Map<String, dynamic>? queryParameters}) async {
    return _dio.post(path, data: data, queryParameters: queryParameters);
  }

  void _setupInterceptors() {
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) async {
        // Inject JWT token
        final token = await _storage.read(key: 'access_token');

        if (token != null && token.isNotEmpty) {
          options.headers['Authorization'] = 'Bearer $token';
          _logger.d('Token injected into request headers');
        } else {
          _logger.w('No auth token found in storage');
        }

        // La chiave AI viaggia solo verso gli endpoint che la useranno.
        if (_aiPaths.contains(options.path)) {
          final settings = await _aiSettings.load();
          options.headers.addAll(AiSettingsService.headers(settings));
        }

        // ID e chiave della banca solo verso gli endpoint della banca, e
        // senza sostituire quelli che la verifica manda prima di salvarli.
        if (options.path.startsWith('/bank/') &&
            !options.headers.containsKey(BankSettingsService.headerAppId)) {
          final banca = await _bankSettings.load();
          options.headers.addAll(BankSettingsService.headersFor(banca));
        }

        // Si registra il percorso, mai le intestazioni: conterrebbero sia il
        // token di sessione sia la chiave AI dell'utente.
        _logger.d('Request: ${options.method} ${options.path}');
        return handler.next(options);
      },
      onResponse: (response, handler) {
        _logger.d(
            'Response: ${response.statusCode} from ${response.requestOptions.path}');
        return handler.next(response);
      },
      onError: (error, handler) async {
        _logger.e('Richiesta fallita: ${error.requestOptions.path} '
            '(${error.response?.statusCode})');

        // Token scaduto: si prova a rinnovarlo e a ripetere la richiesta una
        // volta sola. Prima qui si cancellava e basta, quindi alla scadenza
        // l'utente veniva buttato fuori pur avendo in tasca un refresh token
        // valido.
        final richiesta = error.requestOptions;
        final eScaduto = error.response?.statusCode == 401;
        final giaRiprovata = richiesta.extra['savy_retry'] == true;
        final eLaChiamataDiRinnovo = richiesta.path.contains('/auth/refresh');

        if (eScaduto && !giaRiprovata && !eLaChiamataDiRinnovo) {
          final rinnovato = await _refreshAccessToken();
          if (rinnovato) {
            try {
              // Marcata, così un secondo 401 non innesca un ciclo infinito.
              richiesta.extra['savy_retry'] = true;
              final risposta = await _dio.fetch(richiesta);
              return handler.resolve(risposta);
            } on DioException catch (e) {
              return handler.next(e);
            }
          }
          // Il rinnovo non è riuscito: la sessione è davvero finita.
          await _clearSession();
          onSessionExpired?.call();
        }

        return handler.next(error);
      },
    ));
  }

  /// Rinnova l'access token usando il refresh token conservato.
  ///
  /// Restituisce false se non c'è un refresh token o se il backend lo
  /// rifiuta, nel qual caso la sessione è finita per davvero.
  Future<bool> _refreshAccessToken() async {
    final refreshToken = await _storage.read(key: 'refresh_token');
    if (refreshToken == null || refreshToken.isEmpty) return false;

    try {
      // Un Dio separato, senza interceptor: usare quello principale
      // rimetterebbe l'intestazione con il token scaduto e potrebbe
      // rientrare nella gestione dell'errore.
      final client = Dio(BaseOptions(
        baseUrl: _dio.options.baseUrl,
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(seconds: 70),
        headers: {'Content-Type': 'application/json'},
      ));

      final response = await client.post(
        '/auth/refresh',
        data: {'refresh_token': refreshToken},
      );

      final nuovo = response.data['access_token'] as String?;
      if (nuovo == null || nuovo.isEmpty) return false;

      await _storage.write(key: 'access_token', value: nuovo);
      // Il backend può ruotare anche il refresh token: se ne manda uno
      // nuovo, quello vecchio non vale più.
      final nuovoRefresh = response.data['refresh_token'] as String?;
      if (nuovoRefresh != null && nuovoRefresh.isNotEmpty) {
        await _storage.write(key: 'refresh_token', value: nuovoRefresh);
      }

      _logger.i('Sessione rinnovata');
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _clearSession() async {
    await _storage.delete(key: 'access_token');
    await _storage.delete(key: 'refresh_token');
    await _storage.delete(key: 'user_id');
  }

  // ============================================================================
  // AUTHENTICATION
  // ============================================================================

  /// Come questa sessione compare nell'elenco dei dispositivi collegati.
  static String get deviceName {
    if (kIsWeb) return 'Web';
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return 'Android';
      case TargetPlatform.iOS:
        return 'iPhone';
      case TargetPlatform.macOS:
        return 'Mac';
      case TargetPlatform.windows:
        return 'Windows';
      default:
        return 'Dispositivo';
    }
  }

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _dio.post('/auth/login', data: {
      'email': email,
      'password': password,
      'device_name': deviceName,
    });
    return response.data;
  }

  Future<Map<String, dynamic>> register(
      String email, String password, String fullName) async {
    final response = await _dio.post('/auth/register', data: {
      'email': email,
      'password': password,
      'full_name': fullName,
      'device_name': deviceName,
    });
    return response.data;
  }

  // --------------------------------------------------------------------------
  // ACCESSO CON GOOGLE
  // --------------------------------------------------------------------------

  /// Se questo server sa far entrare con Google.
  ///
  /// Dipende da due variabili d'ambiente del backend: senza, il pulsante
  /// non va mostrato affatto, invece di comparire e fallire al tocco.
  Future<bool> googleLoginEnabled() async {
    final response = await _dio.get('/auth/google/config');
    return (response.data as Map?)?['enabled'] == true;
  }

  /// Apre un accesso con Google e restituisce la pagina da aprire, lo
  /// `state` e il segreto con cui ritirare la sessione.
  Future<Map<String, dynamic>> startGoogleLogin() async {
    final response = await _dio.post('/auth/google/start', data: {
      'device_name': deviceName,
    });
    return (response.data as Map).cast<String, dynamic>();
  }

  /// A che punto è l'accesso: `waiting`, `error` o `ready` con i token.
  Future<Map<String, dynamic>> googleSession({
    required String state,
    required String pollToken,
  }) async {
    final response = await _dio.post('/auth/google/session', data: {
      'state': state,
      'poll_token': pollToken,
    });
    return (response.data as Map).cast<String, dynamic>();
  }

  /// Chiude la sessione di questo dispositivo sul server.
  ///
  /// Se la rete manca si va avanti lo stesso: la sessione locale viene
  /// comunque cancellata, e quella remota scade da sola.
  Future<void> logout() async {
    final refresh = await _storage.read(key: 'refresh_token');
    if (refresh == null || refresh.isEmpty) return;
    try {
      await _dio.post('/auth/logout', data: {'refresh_token': refresh});
    } catch (_) {}
  }

  // ============================================================================
  // SESSIONI
  // ============================================================================

  Future<List<Map<String, dynamic>>> getSessions() async {
    final refresh = await _storage.read(key: 'refresh_token');
    final response = await _dio.get(
      '/auth/sessions',
      options: Options(headers: {
        if (refresh != null && refresh.isNotEmpty) 'X-Refresh-Token': refresh,
      }),
    );
    return (response.data as List).cast<Map<String, dynamic>>();
  }

  Future<void> revokeSession(String sessionId) async {
    await _dio.delete('/auth/sessions/$sessionId');
  }

  Future<void> revokeOtherSessions() async {
    final refresh = await _storage.read(key: 'refresh_token');
    await _dio.delete(
      '/auth/sessions',
      options: Options(headers: {
        if (refresh != null && refresh.isNotEmpty) 'X-Refresh-Token': refresh,
      }),
    );
  }

  Future<Map<String, dynamic>> getCurrentUser() async {
    final response = await _dio.get('/auth/me');
    return response.data;
  }

  // ============================================================================
  // USER SETTINGS
  // ============================================================================

  Future<Map<String, dynamic>> getUserSettings() async {
    final response = await _dio.get('/users/settings');
    return response.data;
  }

  Future<Map<String, dynamic>> updateUserSettings(
      Map<String, dynamic> settings) async {
    final response = await _dio.patch('/users/settings', data: settings);
    return response.data;
  }

  // ============================================================================
  // CATEGORIES
  // ============================================================================

  Future<List<dynamic>> getCategories() async {
    final response = await _dio.get('/categories');
    return response.data;
  }

  Future<Map<String, dynamic>> createCategory({
    required String name,
    required String icon,
    String? color,
    String categoryType = 'expense',
    double budgetMonthly = 0.0,
  }) async {
    final response = await _dio.post('/categories', data: {
      'name': name,
      'icon': icon,
      'color': color,
      'category_type': categoryType,
      'budget_monthly': budgetMonthly,
    });
    return response.data;
  }

  Future<void> deleteCategory(String categoryId) async {
    await _dio.delete('/categories/$categoryId');
  }

  /// Salva l'ordine delle categorie. Basta mandare quelle di un tipo: le
  /// altre restano dove sono.
  Future<void> reorderCategories(List<String> ids) async {
    await _dio.put('/categories/order', data: {'ids': ids});
  }

  Future<Map<String, dynamic>> updateCategory(
      String categoryId, Map<String, dynamic> data) async {
    final response = await _dio.put('/categories/$categoryId', data: data);
    return response.data;
  }

  // ============================================================================
  // TRANSACTIONS
  // ============================================================================

  Future<List<dynamic>> getTransactions({
    String? categoryId,
    String? accountId,
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    final response = await _dio.get('/transactions/', queryParameters: {
      if (categoryId != null) 'category_id': categoryId,
      if (accountId != null) 'account_id': accountId,
      if (startDate != null) 'start_date': isoGiorno(startDate),
      if (endDate != null) 'end_date': isoGiorno(endDate),
      // Senza, il server ne restituisce 50: con la banca collegata erano
      // solo gli ultimi giorni, e la lista sembrava incompleta.
      'limit': 2000,
    });
    // Backend returns {success: true, data: {transactions: [...], count: N}}
    final data = response.data['data'];
    return data['transactions'] as List;
  }

  Future<Map<String, dynamic>> createTransaction({
    required double amount,
    required String description,
    String? categoryId,
    String transactionType = 'expense',
    DateTime? transactionDate,
    String? accountId,
    String? transferAccountId,
  }) async {
    final date = transactionDate ?? DateTime.now();
    final response = await _dio.post('/transactions/', data: {
      'merchant': description, // il backend chiama questo campo 'merchant'
      'amount': amount,
      'transaction_type': transactionType,
      'date':
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}',
      // Un trasferimento non ha categoria: sposta soldi, non li spende.
      'auto_categorize': transactionType != 'transfer',
      if (accountId != null) 'account_id': accountId,
      if (transferAccountId != null) 'transfer_account_id': transferAccountId,
    });
    return response.data;
  }

  /// Modifica un movimento. [campi] contiene solo quello che cambia, con i
  /// nomi del backend; category_id nullo toglie la categoria.
  Future<Map<String, dynamic>> updateTransaction(
      String transactionId, Map<String, dynamic> campi) async {
    final response =
        await _dio.put('/transactions/$transactionId', data: campi);
    return (response.data['data'] as Map).cast<String, dynamic>();
  }

  /// Il movimento come l'ha mandato la banca: {bank, bank_data}. bank_data
  /// è null se la banca non l'ha più rimandato da quando Savy li conserva.
  Future<Map<String, dynamic>> getTransactionBankData(
      String transactionId) async {
    final response = await _dio.get('/transactions/$transactionId/bank-data');
    return (response.data['data'] as Map).cast<String, dynamic>();
  }

  Future<void> deleteTransaction(String transactionId) async {
    await _dio.delete('/transactions/$transactionId');
  }

  Future<Map<String, dynamic>> updateTransactionCategory(
      String transactionId, String categoryId) async {
    final response = await _dio.patch('/transactions/$transactionId/category',
        data: {'category_id': categoryId});
    return response.data;
  }

  /// Segna come visti i movimenti che l'utente ha controllato; con
  /// `reviewed: false` li rimette fra quelli da rivedere.
  Future<void> markTransactionsReviewed(List<String> ids,
      {bool reviewed = true}) async {
    await _dio.post('/transactions/reviewed',
        data: {'ids': ids, 'reviewed': reviewed});
  }

  // ============================================================================
  // BILLS
  // ============================================================================

  Future<List<dynamic>> getBills({bool activeOnly = true}) async {
    final response = await _dio.get('/bills', queryParameters: {
      'active_only': activeOnly,
    });
    return response.data;
  }

  Future<Map<String, dynamic>> createBill({
    required String name,
    required double amount,
    required int dueDay,
    required String category,
    String? provider,
  }) async {
    final response = await _dio.post('/bills', data: {
      'name': name,
      'amount': amount,
      'due_day': dueDay,
      'category': category,
      'provider': provider,
    });
    return response.data;
  }

  Future<Map<String, dynamic>> updateBill(
      String billId, Map<String, dynamic> data) async {
    final response = await _dio.put('/bills/$billId', data: data);
    return response.data;
  }

  Future<void> deleteBill(String billId) async {
    await _dio.delete('/bills/$billId');
  }

  // ============================================================================
  // REPORTS
  // ============================================================================

  /// Con [startDate] il report copre quel periodo invece del mese in corso.
  ///
  /// [categoryIds] restringe le uscite a quelle categorie; «none» sono i
  /// movimenti senza categoria. Assente significa tutte.
  Future<Map<String, dynamic>> getSpendingReport({
    String period = 'monthly',
    String? accountId,
    DateTime? startDate,
    DateTime? endDate,
    List<String>? categoryIds,
  }) async {
    final response = await _dio.post('/reports/spending', data: {
      'period': startDate != null ? 'custom' : period,
      if (startDate != null) 'start_date': isoGiorno(startDate),
      if (endDate != null) 'end_date': isoGiorno(endDate),
      // Assente significa "tutti i conti insieme".
      if (accountId != null) 'account_id': accountId,
      if (categoryIds != null && categoryIds.isNotEmpty)
        'category_ids': categoryIds,
    });
    return response.data;
  }

  // ============================================================================
  // ANALYTICS (DEEP DIVE)
  // ============================================================================

  /// L'analisi approfondita di un periodo.
  ///
  /// Con [startDate] il periodo è quello, e il confronto è con la finestra
  /// di pari durata che finisce il giorno prima; senza, vale [period] fra
  /// `monthly`, `3months` e `yearly`.
  Future<Map<String, dynamic>> getDeepDiveAnalytics({
    String period = 'monthly',
    String? accountId,
    DateTime? startDate,
    DateTime? endDate,
    List<String>? categoryIds,
  }) async {
    final response = await _dio.post('/analytics/deep-dive', data: {
      'period': startDate != null ? 'custom' : period,
      if (startDate != null) 'start_date': isoGiorno(startDate),
      if (endDate != null) 'end_date': isoGiorno(endDate),
      if (accountId != null) 'account_id': accountId,
      if (categoryIds != null && categoryIds.isNotEmpty)
        'category_ids': categoryIds,
    });
    return response.data;
  }

  // ============================================================================
  // CHAT (AI COACH)
  // ============================================================================

  /// Una domanda al coach. `history` sono i messaggi precedenti, dal più
  /// vecchio, come {role: user|assistant, content}: il server non conserva
  /// le conversazioni, e senza non capirebbe «e il mese scorso?».
  Future<Map<String, dynamic>> sendChatMessage(
    String message, {
    List<Map<String, String>> history = const [],
  }) async {
    final response = await _dio.post(
      '/chat',
      data: {'message': message, 'history': history},
      // Il coach può consultare i dati più volte prima di rispondere.
      options: Options(receiveTimeout: const Duration(minutes: 2)),
    );
    return response.data;
  }

  // ============================================================================
  // OPTIMIZATION
  // ============================================================================

  /// Cerca occasioni di risparmio fra le bollette ricorrenti.
  ///
  /// Il percorso corretto è `/optimizations` al plurale: qui era scritto al
  /// singolare, quindi ogni chiamata avrebbe risposto 404. E la risposta è
  /// un oggetto con i totali, non una lista.
  Future<Map<String, dynamic>> scanOptimizations({
    List<String>? categories,
  }) async {
    final response = await _dio.post('/optimizations/scan', data: {
      if (categories != null) 'categories': categories,
    });
    return response.data as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getOptimizationLeads() async {
    final response = await _dio.get('/optimizations/leads');
    return response.data as Map<String, dynamic>;
  }

  // ============================================================================
  // BANK INTEGRATION
  // ============================================================================

  Future<String> startBankLink() async {
    final response = await _dio.post('/banks/link/start');

    if (response.data['success'] == true) {
      return response.data['data']['link'];
    }
    throw Exception(
        'Failed to initiate connection: ${response.data['message']}');
  }

  Future<Map<String, dynamic>> syncBankData() async {
    final response = await _dio.post('/banks/sync');
    if (response.data['success'] == true) {
      return response.data['data'] ?? {};
    }
    throw Exception('Failed to sync bank data: ${response.data['message']}');
  }

  // ============================================================================
  // INTELLIGENZA ARTIFICIALE
  // ============================================================================

  /// Elenco dei fornitori supportati dal backend.
  Future<List<AiProvider>> getAiProviders() async {
    final response = await _dio.get('/ai/providers');
    return AiSettingsService.parseProviders(response.data);
  }

  /// Collauda una chiave prima che l'utente la salvi.
  ///
  /// La chiave viaggia nel corpo e non nell'URL: i parametri di query
  /// finiscono nei log dei server e dei proxy intermedi.
  Future<Map<String, dynamic>> validateAiKey({
    required String provider,
    String? apiKey,
    String? model,
    String? baseUrl,
  }) async {
    final response = await _dio.post('/ai/validate', data: {
      'provider': provider,
      if (apiKey != null && apiKey.isNotEmpty) 'api_key': apiKey,
      if (model != null && model.isNotEmpty) 'model': model,
      if (baseUrl != null && baseUrl.isNotEmpty) 'base_url': baseUrl,
    });
    return response.data as Map<String, dynamic>;
  }

  // ============================================================================
  // CONTI
  // ============================================================================

  Future<AccountsSummary> getAccounts({bool includeArchived = false}) async {
    final response = await _dio.get('/accounts', queryParameters: {
      'include_archived': includeArchived,
    });
    return AccountsSummary.fromJson(response.data as Map<String, dynamic>);
  }

  Future<Account> createAccount({
    required String name,
    String accountType = 'checking',
    double initialBalance = 0,
    String currency = 'EUR',
    String? color,
    double? marketValue,
  }) async {
    final response = await _dio.post('/accounts', data: {
      'name': name,
      'account_type': accountType,
      'initial_balance': initialBalance,
      'currency': currency,
      if (color != null) 'color': color,
      if (marketValue != null) 'market_value': marketValue,
    });
    return Account.fromJson(response.data as Map<String, dynamic>);
  }

  Future<Account> updateAccount(
    String accountId, {
    String? name,
    String? accountType,
    double? initialBalance,
    String? color,
    // Con [setMarketValue] il valore si manda anche nullo, e nullo lo toglie.
    double? marketValue,
    bool setMarketValue = false,
  }) async {
    final response = await _dio.put('/accounts/$accountId', data: {
      if (name != null) 'name': name,
      if (accountType != null) 'account_type': accountType,
      if (initialBalance != null) 'initial_balance': initialBalance,
      if (color != null) 'color': color,
      if (setMarketValue) 'market_value': marketValue,
    });
    return Account.fromJson(response.data as Map<String, dynamic>);
  }

  /// Salva l'ordine dei conti. Gli archiviati, se non ci sono, restano
  /// dove sono.
  Future<void> reorderAccounts(List<String> ids) async {
    await _dio.put('/accounts/order', data: {'ids': ids});
  }

  /// Chiude o riapre un conto.
  ///
  /// Archiviare non tocca i movimenti: il conto sparisce dalle scelte e dal
  /// totale, ma i report sui periodi passati restano quelli di sempre.
  Future<Account> archiveAccount(String accountId,
      {bool archived = true}) async {
    final response = await _dio.post(
      '/accounts/$accountId/archive',
      queryParameters: {'archived': archived},
    );
    return Account.fromJson(response.data as Map<String, dynamic>);
  }

  /// Elimina un conto senza movimenti. Con dei movimenti il backend
  /// risponde 409 e va archiviato invece che cancellato.
  Future<void> deleteAccount(String accountId) async {
    await _dio.delete('/accounts/$accountId');
  }

  /// Quanti movimenti provengono da un import di estratto conto.
  Future<int> countImportedTransactions() async {
    final response = await _dio.get('/transactions/imported');
    return (response.data['data']['count'] as num?)?.toInt() ?? 0;
  }

  /// Cancella i movimenti arrivati da un import, lasciando quelli scritti
  /// a mano. Restituisce quanti ne ha eliminati.
  Future<int> deleteImportedTransactions() async {
    final response = await _dio.delete('/transactions/imported');
    return (response.data['data']['deleted'] as num?)?.toInt() ?? 0;
  }

  /// Manda l'estratto conto al server, che lo legge e restituisce i
  /// movimenti già categorizzati dove ha potuto.
  ///
  /// Il file lo interpreta il backend: là ci sono le librerie per Excel e
  /// PDF, e soprattutto è là che vive l'AI dell'utente.
  Future<Map<String, dynamic>> analyzeStatement({
    required String filename,
    required List<int> bytes,
  }) async {
    final form = FormData.fromMap({
      'file': MultipartFile.fromBytes(bytes, filename: filename),
    });
    final response = await _dio.post(
      '/transactions/import/analyze',
      data: form,
      options: Options(
        // Un PDF di più pagine letto dal modello richiede parecchie
        // chiamate: qui l'attesa normale non basta.
        receiveTimeout: const Duration(minutes: 4),
        sendTimeout: const Duration(minutes: 2),
      ),
    );
    return (response.data['data'] as Map).cast<String, dynamic>();
  }

  /// Importa righe di un estratto conto. Risponde con quante sono entrate,
  /// quante erano doppie e quante restano da categorizzare.
  Future<Map<String, dynamic>> importTransactions({
    required String accountId,
    required List<Map<String, dynamic>> rows,
  }) async {
    final response = await _dio.post('/transactions/import', data: {
      'account_id': accountId,
      'rows': rows,
    });
    return (response.data['data'] as Map).cast<String, dynamic>();
  }

  // ============================================================================
  // COLLEGAMENTO BANCA
  // ============================================================================

  Future<String> getBankRedirectUrl() async {
    final response = await _dio.get('/bank/redirect-url');
    return response.data['redirect_url'] as String;
  }

  /// Controlla un'applicazione Enable Banking prima di salvarla: risponde
  /// con `ok` e, se qualcosa non va, i problemi da sistemare.
  Future<Map<String, dynamic>> verifyBankApp({
    required String appId,
    required String privateKey,
  }) async {
    final response = await _dio.post(
      '/bank/verify',
      options: Options(headers: BankSettingsService.headers(appId, privateKey)),
    );
    return (response.data as Map).cast<String, dynamic>();
  }

  Future<List<Map<String, dynamic>>> getBankAspsps(
      {String country = 'IT'}) async {
    final response =
        await _dio.get('/bank/aspsps', queryParameters: {'country': country});
    return _mappe(response.data['aspsps']);
  }

  /// Apre l'autorizzazione: restituisce la pagina della banca e lo stato
  /// con cui seguirne l'esito.
  Future<Map<String, dynamic>> startBankAuth({
    required String aspspName,
    String country = 'IT',
  }) async {
    final response = await _dio.post('/bank/auth', data: {
      'aspsp_name': aspspName,
      'country': country,
    });
    return (response.data as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> getBankAuthStatus(String state) async {
    final response = await _dio.get('/bank/auth/$state');
    return (response.data as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> completeBankConnection(String state) async {
    final response =
        await _dio.post('/bank/connections', data: {'state': state});
    return (response.data as Map).cast<String, dynamic>();
  }

  Future<List<Map<String, dynamic>>> getBankConnections() async {
    final response = await _dio.get('/bank/connections');
    return _mappe(response.data['connections']);
  }

  Future<void> updateBankLink(String linkId, String? accountId) async {
    await _dio.put('/bank/links/$linkId', data: {'account_id': accountId});
  }

  /// Se il saldo del conto di Savy segue quello della banca. Manda solo
  /// questo campo: un `account_id` assente lascia l'abbinamento com'è.
  Future<void> setBankLinkBalance(String linkId, bool useBalance) async {
    await _dio.put('/bank/links/$linkId', data: {'use_balance': useBalance});
  }

  /// Rilegge adesso il saldo di un conto della banca e ci allinea Savy.
  /// Risponde con i saldi letti e, se non ha potuto allineare, il perché.
  Future<Map<String, dynamic>> alignBankBalance(String linkId) async {
    final response = await _dio.post('/bank/links/$linkId/balance');
    return (response.data as Map).cast<String, dynamic>();
  }

  /// Scarica i movimenti nuovi. `manual` dice alla banca che l'utente è
  /// davanti all'app, e in quel caso il limite di letture non si applica.
  Future<Map<String, dynamic>> syncBank({bool manual = false}) async {
    final response = await _dio.post(
      '/bank/sync',
      queryParameters: {'manual': manual},
      options: Options(receiveTimeout: const Duration(minutes: 4)),
    );
    return (response.data as Map).cast<String, dynamic>();
  }

  Future<void> deleteBankConnection(String connectionId) async {
    await _dio.delete('/bank/connections/$connectionId');
  }

  static List<Map<String, dynamic>> _mappe(Object? elenco) =>
      ((elenco as List?) ?? const [])
          .whereType<Map>()
          .map((e) => e.cast<String, dynamic>())
          .toList();

  // ============================================================================
  // REGOLE DI CATEGORIZZAZIONE
  // ============================================================================

  Future<List<Map<String, dynamic>>> getRules() async {
    final response = await _dio.get('/rules');
    return (response.data as List).cast<Map<String, dynamic>>();
  }

  Future<Map<String, dynamic>> createRule({
    required String merchantPattern,
    required String categoryId,
  }) async {
    final response = await _dio.post('/rules', data: {
      'merchant_pattern': merchantPattern,
      'category_id': categoryId,
    });
    return response.data as Map<String, dynamic>;
  }

  Future<void> deleteRule(String ruleId) async {
    await _dio.delete('/rules/$ruleId');
  }

  // ============================================================================
  // I TUOI DATI
  // ============================================================================

  /// Tutti i dati dell'utente in un JSON, così come li tiene il server.
  Future<List<int>> exportMyData() async {
    final response = await _dio.get<List<int>>(
      '/gdpr/export-data',
      options: Options(responseType: ResponseType.bytes),
    );
    return response.data ?? const [];
  }

  /// Cancella profilo, conti, movimenti, categorie e bollette. Irreversibile.
  Future<void> deleteMyAccount() async {
    await _dio.delete('/gdpr/delete-account');
  }
}
