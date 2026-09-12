import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:logger/logger.dart';

import 'package:savy_frontend/core/services/ai_settings_service.dart';
import 'package:savy_frontend/core/services/storage_helper.dart';

/// Centralized API client for all backend communication
class ApiClient {
  /// Percorsi le cui richieste possono usare l'intelligenza artificiale.
  /// Solo a questi viene allegata la chiave dell'utente: non ha senso, e non
  /// sarebbe prudente, spedirla anche alle chiamate che non la useranno.
  static const _aiPaths = {'/chat', '/transactions/', '/transactions'};

  final Dio _dio;
  final FlutterSecureStorage _storage;
  final AiSettingsService _aiSettings;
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
  })  : _storage = storage ?? StorageHelper.instance,
        _aiSettings = aiSettings ?? AiSettingsService(),
        _dio = Dio(BaseOptions(
          baseUrl: baseUrl,
          connectTimeout: const Duration(seconds: 10),
          receiveTimeout: const Duration(seconds: 10),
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
        _logger.e(
          'Request failed: ${error.message}',
          error: error.error,
          stackTrace: error.stackTrace,
        );

        // Handle 401 (token expired)
        if (error.response?.statusCode == 401) {
          _logger.w('Unauthorized - clearing token');
          await _storage.delete(key: 'access_token');
          // Navigation to login should be handled by the UI layer
        }

        return handler.next(error);
      },
    ));
  }

  // ============================================================================
  // AUTHENTICATION
  // ============================================================================

  Future<Map<String, dynamic>> login(String email, String password) async {
    final response = await _dio.post('/auth/login', data: {
      'email': email,
      'password': password,
    });
    return response.data;
  }

  Future<Map<String, dynamic>> register(
      String email, String password, String fullName) async {
    final response = await _dio.post('/auth/register', data: {
      'email': email,
      'password': password,
      'full_name': fullName,
    });
    return response.data;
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

  Future<Map<String, dynamic>> updateCategory(
      String categoryId, Map<String, dynamic> data) async {
    final response = await _dio.put('/categories/$categoryId', data: data);
    return response.data;
  }

  // ============================================================================
  // TRANSACTIONS
  // ============================================================================

  Future<List<dynamic>> getTransactions({String? categoryId}) async {
    final response = await _dio.get('/transactions', queryParameters: {
      if (categoryId != null) 'category_id': categoryId,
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
  }) async {
    final date = transactionDate ?? DateTime.now();
    final response = await _dio.post('/transactions/', data: {
      'merchant': description, // Backend expects 'merchant', not 'description'
      'amount': amount,
      'transaction_type': transactionType,
      'date':
          '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}', // YYYY-MM-DD format
      'auto_categorize': true,
    });
    return response.data;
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

  Future<Map<String, dynamic>> getSpendingReport(
      {String period = 'monthly'}) async {
    final response = await _dio.post('/reports/spending', data: {
      'period': period,
    });
    return response.data;
  }

  // ============================================================================
  // ANALYTICS (DEEP DIVE)
  // ============================================================================

  Future<Map<String, dynamic>> getDeepDiveAnalytics(
      {String period = 'monthly'}) async {
    final response = await _dio.post('/analytics/deep-dive', data: {
      'period': period,
    });
    return response.data;
  }

  // ============================================================================
  // CHAT (AI COACH)
  // ============================================================================

  Future<Map<String, dynamic>> sendChatMessage(String message) async {
    final response = await _dio.post('/chat', data: {
      'message': message,
    });
    return response.data;
  }

  // ============================================================================
  // OPTIMIZATION
  // ============================================================================

  Future<List<dynamic>> scanOptimizations() async {
    final response = await _dio.post('/optimization/scan');
    return response.data;
  }

  Future<Map<String, dynamic>> getOptimizationLeads() async {
    final response = await _dio.get('/optimization/leads');
    return response.data;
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
}
