import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/accounts/presentation/providers/accounts_provider.dart';
import '../services/bank_settings_service.dart';
import 'app_providers.dart';

final bankSettingsServiceProvider = Provider<BankSettingsService>(
  (ref) => BankSettingsService(),
);

/// L'applicazione Enable Banking salvata su questo dispositivo.
final bankSettingsProvider =
    AsyncNotifierProvider<BankSettingsNotifier, BankSettings>(
  BankSettingsNotifier.new,
);

class BankSettingsNotifier extends AsyncNotifier<BankSettings> {
  @override
  Future<BankSettings> build() => ref.read(bankSettingsServiceProvider).load();

  Future<void> save(BankSettings settings) async {
    await ref.read(bankSettingsServiceProvider).save(settings);
    state = AsyncData(settings);
  }

  Future<void> clear() async {
    await ref.read(bankSettingsServiceProvider).clear();
    state = const AsyncData(BankSettings());
  }
}

final bankConfiguredProvider = Provider<bool>((ref) {
  return ref.watch(bankSettingsProvider).maybeWhen(
        data: (settings) => settings.isUsable,
        orElse: () => false,
      );
});

/// Le banche collegate, con i conti e il loro abbinamento.
final bankConnectionsProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return ref.watch(apiClientProvider).getBankConnections();
});

/// L'indirizzo da incollare fra gli «Allowed redirect URLs».
final bankRedirectUrlProvider = FutureProvider<String>((ref) async {
  return ref.watch(apiClientProvider).getBankRedirectUrl();
});

/// Le banche disponibili in Italia.
final bankAspspsProvider =
    FutureProvider<List<Map<String, dynamic>>>((ref) async {
  return ref.watch(apiClientProvider).getBankAspsps();
});

/// Dopo una sincronizzazione, le schermate che mostrano movimenti e saldi
/// vanno ricaricate.
void aggiornaDopoBanca(WidgetRef ref) {
  ref.invalidate(transactionsProvider);
  ref.invalidate(dashboardDataProvider);
  ref.invalidate(spendingReportProvider);
  ref.invalidate(deepDiveProvider);
  ref.invalidate(bankConnectionsProvider);
  ref.read(accountsProvider.notifier).refresh();
}

/// Un'autorizzazione aperta e non ancora completata.
///
/// Si conserva perché fra l'apertura della pagina della banca e il ritorno
/// in Savy il sistema può chiudere l'app — capita spesso con la PWA su
/// iPhone — e senza lo stato il consenso appena dato andrebbe perso.
class BankPending {
  final String state;
  final String bank;
  final String url;
  final DateTime startedAt;

  const BankPending({
    required this.state,
    required this.bank,
    required this.url,
    required this.startedAt,
  });

  /// Il backend dimentica le autorizzazioni dopo un'ora.
  bool get isFresh =>
      DateTime.now().difference(startedAt) < const Duration(minutes: 55);
}

class BankPendingStore {
  static const _state = 'bank_pending_state';
  static const _bank = 'bank_pending_bank';
  static const _url = 'bank_pending_url';
  static const _at = 'bank_pending_at';

  static Future<void> save(BankPending pending) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_state, pending.state);
      await prefs.setString(_bank, pending.bank);
      await prefs.setString(_url, pending.url);
      await prefs.setString(_at, pending.startedAt.toIso8601String());
    } catch (_) {
      // Senza preferenze l'attesa funziona lo stesso, finché l'app resta aperta.
    }
  }

  static Future<BankPending?> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final state = prefs.getString(_state);
      final at = DateTime.tryParse(prefs.getString(_at) ?? '');
      if (state == null || at == null) return null;
      final pending = BankPending(
        state: state,
        bank: prefs.getString(_bank) ?? 'la banca',
        url: prefs.getString(_url) ?? '',
        startedAt: at,
      );
      if (pending.isFresh) return pending;
      await clear();
      return null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> clear() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await Future.wait([
        prefs.remove(_state),
        prefs.remove(_bank),
        prefs.remove(_url),
        prefs.remove(_at),
      ]);
    } catch (_) {}
  }
}
