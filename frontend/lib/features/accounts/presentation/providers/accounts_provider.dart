import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../data/models/account_model.dart';

/// I conti dell'utente con i saldi.
final accountsProvider =
    AsyncNotifierProvider<AccountsNotifier, AccountsSummary>(
        AccountsNotifier.new);

class AccountsNotifier extends AsyncNotifier<AccountsSummary> {
  @override
  Future<AccountsSummary> build() async {
    final api = ref.watch(apiClientProvider);
    return api.getAccounts();
  }

  Future<void> refresh() async {
    state = const AsyncLoading();
    state =
        await AsyncValue.guard(() => ref.read(apiClientProvider).getAccounts());
  }

  Future<Account> create({
    required String name,
    required String accountType,
    required double initialBalance,
    String? color,
    double? marketValue,
  }) async {
    final creato = await ref.read(apiClientProvider).createAccount(
          name: name,
          accountType: accountType,
          initialBalance: initialBalance,
          color: color,
          marketValue: marketValue,
        );
    await refresh();
    return creato;
  }

  /// Rinominato da "update": AsyncNotifier ne ha già uno con quel nome.
  Future<void> modifica(
    String accountId, {
    String? name,
    String? accountType,
    double? initialBalance,
    String? color,
    double? marketValue,
    bool setMarketValue = false,
  }) async {
    await ref.read(apiClientProvider).updateAccount(
          accountId,
          name: name,
          accountType: accountType,
          initialBalance: initialBalance,
          color: color,
          marketValue: marketValue,
          setMarketValue: setMarketValue,
        );
    await refresh();
  }

  /// Mette i conti nell'ordine dato. La lista si aggiorna subito, senza
  /// aspettare il server: vedere i conti tornare al posto di prima per un
  /// istante, dopo averli spostati, sembrerebbe un errore.
  Future<void> riordina(List<String> ids) async {
    final attuale = state.valueOrNull;
    if (attuale != null) {
      final posto = {for (var i = 0; i < ids.length; i++) ids[i]: i};
      final ordinati = [...attuale.accounts]..sort((a, b) =>
          (posto[a.id] ?? ids.length).compareTo(posto[b.id] ?? ids.length));
      state = AsyncData(AccountsSummary(
        accounts: ordinati,
        totalBalance: attuale.totalBalance,
        currency: attuale.currency,
      ));
    }
    try {
      await ref.read(apiClientProvider).reorderAccounts(ids);
    } finally {
      // Senza passare dal caricamento, che svuoterebbe la dashboard per un
      // attimo: se il server ha rifiutato, i conti tornano com'erano.
      state = await AsyncValue.guard(
          () => ref.read(apiClientProvider).getAccounts());
    }
  }

  Future<void> archive(String accountId, {bool archived = true}) async {
    await ref
        .read(apiClientProvider)
        .archiveAccount(accountId, archived: archived);
    await refresh();
  }

  Future<void> delete(String accountId) async {
    await ref.read(apiClientProvider).deleteAccount(accountId);
    await refresh();
  }
}

/// Conto attualmente selezionato per i filtri, oppure null per "tutti".
///
/// È uno stato condiviso di proposito: scegliendo un conto nella dashboard
/// ci si aspetta di ritrovarlo selezionato anche nei report, invece di
/// doverlo riscegliere in ogni schermata.
final selectedAccountProvider = StateProvider<String?>((ref) => null);

/// I conti attivi, pronti da mostrare in un menu di scelta.
final activeAccountsProvider = Provider<List<Account>>((ref) {
  return ref.watch(accountsProvider).maybeWhen(
        data: (s) => s.accounts.where((a) => !a.isArchived).toList(),
        orElse: () => const <Account>[],
      );
});

/// Il conto selezionato, se ce n'è uno.
final currentAccountProvider = Provider<Account?>((ref) {
  final id = ref.watch(selectedAccountProvider);
  if (id == null) return null;
  return ref.watch(accountsProvider).maybeWhen(
        data: (s) => s.byId(id),
        orElse: () => null,
      );
});
