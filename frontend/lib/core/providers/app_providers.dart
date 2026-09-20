import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/accounts/presentation/providers/accounts_provider.dart';
import '../constants/env.dart';
import 'auth_provider.dart';
import 'report_filters.dart';
import '../services/api_client.dart';
import '../services/storage_helper.dart';

// API Client Provider
final apiClientProvider = Provider<ApiClient>((ref) {
  return ApiClient(
    baseUrl: Env.apiBaseUrl,
    // Quando la sessione scade e non è rinnovabile, lo stato di
    // autenticazione deve saperlo: è quello che il router osserva per
    // riportare al login.
    onSessionExpired: () {
      ref.read(authStateProvider.notifier).logout();
    },
  );
});

// Helper to check if user is authenticated before making API calls
Future<bool> _isAuthenticated() async {
  final storage = StorageHelper.instance;
  final token = await storage.read(key: 'access_token');
  return token != null && token.isNotEmpty;
}

/// Se questo server sa far entrare con Google.
///
/// Non richiede di essere autenticati: serve proprio a chi non lo è
/// ancora. Se la richiesta non riesce si risponde «no»: meglio un modo di
/// entrare in meno che un pulsante che non può funzionare.
final googleLoginEnabledProvider = FutureProvider<bool>((ref) async {
  try {
    return await ref.watch(apiClientProvider).googleLoginEnabled();
  } catch (_) {
    return false;
  }
});

// Dashboard Data Provider
final dashboardDataProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  // Check authentication first
  if (!await _isAuthenticated()) {
    throw Exception('Not authenticated');
  }

  final apiClient = ref.watch(apiClientProvider);
  final profile = await apiClient.getCurrentUser();
  final settings = await apiClient.getUserSettings();
  final bills = await apiClient.getBills(activeOnly: true);
  final reportData = await apiClient.getSpendingReport(period: 'monthly');

  return {
    'profile': profile,
    'settings': settings,
    'bills': bills,
    'report': reportData,
  };
});

// Transactions Provider
final transactionsProvider = FutureProvider<List<dynamic>>((ref) async {
  if (!await _isAuthenticated()) {
    return [];
  }
  final apiClient = ref.watch(apiClientProvider);
  // Segue il conto selezionato: null significa tutti i conti insieme.
  final conto = ref.watch(selectedAccountProvider);
  return await apiClient.getTransactions(accountId: conto);
});

/// I movimenti di una categoria in un periodo. «none» è la categoria dei
/// movimenti senza categoria.
typedef RicercaCategoria = ({String categoryId, DateTime dal, DateTime al});

final categoryTransactionsProvider = FutureProvider.autoDispose
    .family<List<dynamic>, RicercaCategoria>((ref, ricerca) async {
  if (!await _isAuthenticated()) {
    return [];
  }
  final apiClient = ref.watch(apiClientProvider);
  // Come il report da cui spesso si arriva: stesso conto, stessi numeri.
  final conto = ref.watch(selectedAccountProvider);
  return apiClient.getTransactions(
    categoryId: ricerca.categoryId,
    accountId: conto,
    startDate: ricerca.dal,
    endDate: ricerca.al,
  );
});

// Categories Provider
final categoriesProvider = FutureProvider<List<dynamic>>((ref) async {
  if (!await _isAuthenticated()) {
    return [];
  }
  final apiClient = ref.watch(apiClientProvider);
  return await apiClient.getCategories();
});

// Bills Provider
final billsProvider = FutureProvider<List<dynamic>>((ref) async {
  if (!await _isAuthenticated()) {
    return [];
  }
  final apiClient = ref.watch(apiClientProvider);
  return await apiClient.getBills(activeOnly: true);
});

// User Settings Provider
final userSettingsProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  if (!await _isAuthenticated()) {
    return {};
  }
  final apiClient = ref.watch(apiClientProvider);
  return await apiClient.getUserSettings();
});

// Spending Report Provider
final spendingReportProvider =
    FutureProvider<Map<String, dynamic>>((ref) async {
  if (!await _isAuthenticated()) {
    return {};
  }
  final apiClient = ref.watch(apiClientProvider);
  // Il report segue il filtro dei conti come i movimenti: senza questo le
  // pillole del conto cambiavano selezione ma i numeri restavano quelli
  // di tutti i conti.
  final conto = ref.watch(selectedAccountProvider);
  final filtri = ref.watch(reportFiltersProvider);
  return await apiClient.getSpendingReport(
    accountId: conto,
    startDate: filtri.periodo.dal,
    endDate: filtri.periodo.al,
    categoryIds: filtri.categorieRichieste,
  );
});

/// L'analisi approfondita dello stesso periodo che si sta guardando nel
/// report.
///
/// Prima aveva un suo selettore con tre voci fisse — mese, tre mesi, anno
/// in corso — e ignorava sia il conto sia le categorie: i numeri delle due
/// schermate potevano parlare di periodi diversi senza che si capisse
/// perché. Ora la sorgente del periodo è una sola.
final deepDiveProvider = FutureProvider<Map<String, dynamic>>((ref) async {
  if (!await _isAuthenticated()) {
    return {};
  }
  final apiClient = ref.watch(apiClientProvider);
  final conto = ref.watch(selectedAccountProvider);
  final filtri = ref.watch(reportFiltersProvider);
  return await apiClient.getDeepDiveAnalytics(
    accountId: conto,
    startDate: filtri.periodo.dal,
    endDate: filtri.periodo.al,
    categoryIds: filtri.categorieRichieste,
  );
});

/// Dopo aver creato, modificato o eliminato un movimento cambiano la lista,
/// i report e i saldi: tutto ciò che li mostra va riletto.
void aggiornaDopoMovimento(WidgetRef ref) {
  ref.invalidate(transactionsProvider);
  ref.invalidate(categoryTransactionsProvider);
  ref.invalidate(dashboardDataProvider);
  ref.invalidate(spendingReportProvider);
  ref.invalidate(deepDiveProvider);
  ref.read(accountsProvider.notifier).refresh();
}
