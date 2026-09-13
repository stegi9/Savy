import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/accounts/presentation/providers/accounts_provider.dart';
import '../constants/env.dart';
import 'auth_provider.dart';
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
  return await apiClient.getSpendingReport(
    period: 'monthly',
    accountId: conto,
  );
});

// Deep Dive Analytics Provider (with period parameter)
final deepDiveAnalyticsProvider =
    FutureProvider.family<Map<String, dynamic>, String>((ref, period) async {
  if (!await _isAuthenticated()) {
    return {};
  }
  final apiClient = ref.watch(apiClientProvider);
  return await apiClient.getDeepDiveAnalytics(period: period);
});
