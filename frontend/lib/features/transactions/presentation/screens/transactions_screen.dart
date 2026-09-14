import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/data/models/account_model.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../../accounts/presentation/widgets/account_selector.dart';
import '../../data/models/transaction_model.dart';
import '../widgets/new_transaction_sheet.dart';

/// Movimenti raggruppati per giorno, con il filtro per conto.
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _filter = 'all';

  static const _filtri = {
    'all': 'Tutti i movimenti',
    'review': 'Da categorizzare',
    'income': 'Solo entrate',
    'expense': 'Solo uscite',
  };

  @override
  Widget build(BuildContext context) {
    ref.watch(privacyProvider);
    final p = context.savy;
    final movimentiAsync = ref.watch(transactionsProvider);
    final conti = ref.watch(activeAccountsProvider);
    final selezionato = ref.watch(currentAccountProvider);
    final categorie = {
      for (final c in (ref.watch(categoriesProvider).valueOrNull ?? const [])
          .whereType<Map>())
        if (c['id'] != null) c['id'].toString(): c.cast<String, dynamic>(),
    };

    final movimenti = movimentiAsync.valueOrNull
        ?.whereType<Map>()
        .map((t) => TransactionModel.fromJson(t.cast<String, dynamic>()))
        .where(_passaFiltro)
        .toList()
      ?..sort((a, b) {
        final perData = b.transactionDate.compareTo(a.transactionDate);
        return perData != 0 ? perData : b.createdAt.compareTo(a.createdAt);
      });

    final conPillole = conti.length > 1;
    final altezzaTestata =
        MediaQuery.paddingOf(context).top + (conPillole ? 146 : 100);

    final riepilogo = movimenti == null
        ? 'Caricamento…'
        : '${movimenti.length} ${movimenti.length == 1 ? 'movimento' : 'movimenti'}'
            ' · ${selezionato?.name ?? 'tutti i conti'}'
            '${_filter == 'all' ? '' : ' · ${_filtri[_filter]!.toLowerCase()}'}';

    return Scaffold(
      body: Stack(
        children: [
          RefreshIndicator(
            edgeOffset: altezzaTestata,
            onRefresh: () async => ref.invalidate(transactionsProvider),
            child: CustomScrollView(
              slivers: [
                SliverPersistentHeader(
                  pinned: true,
                  delegate: _Testata(
                    altezza: altezzaTestata,
                    child: SavyGlass(
                      border: Border(bottom: BorderSide(color: p.stroke)),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 8, 0),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Movimenti',
                                    style: TextStyle(
                                      fontSize: 26,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.8,
                                      color: p.ink,
                                    ),
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Importa estratto conto',
                                  onPressed: () =>
                                      context.push('/transactions/import'),
                                  icon: Icon(Icons.upload_file_outlined,
                                      color: p.ink2),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: 'Filtra',
                                  initialValue: _filter,
                                  icon: Icon(
                                    Icons.filter_list_rounded,
                                    color: _filter == 'all'
                                        ? p.ink2
                                        : AppColors.primary,
                                  ),
                                  onSelected: (v) =>
                                      setState(() => _filter = v),
                                  itemBuilder: (_) => [
                                    for (final e in _filtri.entries)
                                      PopupMenuItem(
                                        value: e.key,
                                        child: Text(e.value),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                            child: Text(
                              riepilogo,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, color: p.ink2),
                            ),
                          ),
                          if (conPillole) ...[
                            AccountFilterBar(
                              onChanged: (_) =>
                                  ref.invalidate(transactionsProvider),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                ...movimentiAsync.when(
                  loading: () => const [
                    SliverFillRemaining(
                        hasScrollBody: false, child: SavyLoading()),
                  ],
                  error: (_, __) => [
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: SavyErrorState(
                        onRetry: () => ref.invalidate(transactionsProvider),
                      ),
                    ),
                  ],
                  data: (_) => movimenti!.isEmpty
                      ? [
                          SliverFillRemaining(
                            hasScrollBody: false,
                            child: SavyEmptyState(
                              icon: _filter == 'review'
                                  ? Icons.check_rounded
                                  : Icons.receipt_long_outlined,
                              title: _filter == 'review'
                                  ? 'Tutto in ordine'
                                  : 'Nessun movimento',
                              message: _filter == 'review'
                                  ? 'Ogni movimento ha la sua categoria.'
                                  : 'Tocca «Nuova» per registrare la prima '
                                      'spesa o entrata.',
                            ),
                          ),
                        ]
                      : _gruppi(movimenti, categorie, conti, selezionato),
                ),
              ],
            ),
          ),
          Positioned(
            right: 20,
            bottom: savyBottomSpace(context, 14),
            child: const _PulsanteNuova(),
          ),
        ],
      ),
    );
  }

  bool _passaFiltro(TransactionModel t) {
    switch (_filter) {
      case 'review':
        return t.transactionType != 'transfer' &&
            (t.needsReview || t.categoryId == null);
      case 'income':
        return t.transactionType == 'income';
      case 'expense':
        return t.transactionType == 'expense';
      default:
        return true;
    }
  }

  List<Widget> _gruppi(
    List<TransactionModel> movimenti,
    Map<String, Map<String, dynamic>> categorie,
    List<Account> conti,
    Account? selezionato,
  ) {
    final perGiorno = <DateTime, List<TransactionModel>>{};
    for (final t in movimenti) {
      final d = t.transactionDate;
      perGiorno.putIfAbsent(DateTime(d.year, d.month, d.day), () => []).add(t);
    }
    final giorni = perGiorno.keys.toList()..sort((a, b) => b.compareTo(a));
    final contiPerId = {for (final c in conti) c.id: c};

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
        sliver: SliverList.builder(
          itemCount: giorni.length,
          itemBuilder: (context, i) => _GruppoGiorno(
            giorno: giorni[i],
            movimenti: perGiorno[giorni[i]]!,
            categorie: categorie,
            conti: conti.length > 1 ? contiPerId : const {},
            contoSelezionato: selezionato?.id,
            onTap: _scegliCategoria,
            onElimina: _deleteTransaction,
          ),
        ),
      ),
      SliverToBoxAdapter(
        child: Padding(
          padding:
              EdgeInsets.fromLTRB(20, 22, 20, savyBottomSpace(context, 90)),
          child: Text(
            'Fine dei movimenti',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12.5, color: context.savy.ink3),
          ),
        ),
      ),
    ];
  }

  Future<void> _scegliCategoria(TransactionModel t) async {
    // Un trasferimento sposta soldi, non li spende: non ha categoria.
    if (t.transactionType == 'transfer') return;

    ref.invalidate(categoriesProvider);
    final categorie = await ref.read(categoriesProvider.future);
    if (!mounted) return;

    final adatte = categorie
        .whereType<Map>()
        .map((c) => c.cast<String, dynamic>())
        .where((c) => (c['category_type'] ?? 'expense') == t.transactionType)
        .toList(growable: false);

    final scelta = await showSavySheet<String>(
      context,
      builder: (_) => _SceltaCategoria(
        movimento: t,
        categorie: adatte,
      ),
    );
    if (!mounted || scelta == null) return;
    if (scelta == _SceltaCategoria.nuova) {
      context.push('/categories/new?tipo=${t.transactionType}');
      return;
    }
    await _updateCategory(t.id, scelta);
  }

  Future<void> _updateCategory(String transactionId, String categoryId) async {
    try {
      await ref
          .read(apiClientProvider)
          .updateTransactionCategory(transactionId, categoryId);
      ref.invalidate(transactionsProvider);
      ref.invalidate(dashboardDataProvider);
      ref.invalidate(spendingReportProvider);
      if (mounted) savySnack(context, 'Categoria aggiornata');
    } catch (e) {
      if (mounted) savySnack(context, savyErrorMessage(e), error: true);
    }
  }

  Future<bool> _deleteTransaction(TransactionModel t) async {
    final conferma = await savyConfirm(
      context,
      title: 'Eliminare il movimento?',
      message: '«${t.description}» sparisce dall\'elenco e dai saldi. '
          'L\'operazione non si annulla.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!conferma) return false;

    try {
      await ref.read(apiClientProvider).deleteTransaction(t.id);
      ref.invalidate(transactionsProvider);
      ref.invalidate(dashboardDataProvider);
      ref.invalidate(spendingReportProvider);
      ref.read(accountsProvider.notifier).refresh();
      if (mounted) savySnack(context, 'Movimento eliminato');
      return true;
    } catch (e) {
      if (mounted) savySnack(context, savyErrorMessage(e), error: true);
      return false;
    }
  }
}

class _Testata extends SliverPersistentHeaderDelegate {
  final double altezza;
  final Widget child;

  _Testata({required this.altezza, required this.child});

  @override
  double get minExtent => altezza;

  @override
  double get maxExtent => altezza;

  @override
  Widget build(BuildContext context, double shrinkOffset, bool overlaps) =>
      SizedBox.expand(child: child);

  @override
  bool shouldRebuild(covariant _Testata oldDelegate) => true;
}

class _PulsanteNuova extends StatelessWidget {
  const _PulsanteNuova();

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: 'Nuovo movimento',
      excludeSemantics: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: SavyPalette.glow(AppColors.primary, alpha: 0.42),
        ),
        child: Material(
          color: AppColors.primary,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openNewTransaction(context),
            child: const Padding(
              padding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.add_rounded, color: Colors.white, size: 20),
                  SizedBox(width: 6),
                  Text(
                    'Nuova',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GruppoGiorno extends StatelessWidget {
  final DateTime giorno;
  final List<TransactionModel> movimenti;
  final Map<String, Map<String, dynamic>> categorie;
  final Map<String, Account> conti;
  final String? contoSelezionato;
  final ValueChanged<TransactionModel> onTap;
  final Future<bool> Function(TransactionModel) onElimina;

  const _GruppoGiorno({
    required this.giorno,
    required this.movimenti,
    required this.categorie,
    required this.conti,
    required this.contoSelezionato,
    required this.onTap,
    required this.onElimina,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    var totale = 0.0;
    for (final t in movimenti) {
      if (t.transactionType == 'income') totale += t.amount;
      if (t.transactionType == 'expense') totale -= t.amount;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    Fmt.dayHeader(giorno).toUpperCase(),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: p.ink3,
                    ),
                  ),
                ),
                if (totale != 0)
                  Text(
                    Fmt.euro(totale, signed: true),
                    style: TextStyle(fontSize: 12.5, color: p.ink3),
                  ),
              ],
            ),
          ),
          SavyCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < movimenti.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.stroke),
                  _RigaMovimento(
                    movimento: movimenti[i],
                    categoria: categorie[movimenti[i].categoryId],
                    conto: conti[movimenti[i].accountId],
                    contoSelezionato: contoSelezionato,
                    onTap: () => onTap(movimenti[i]),
                    onElimina: () => onElimina(movimenti[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RigaMovimento extends StatelessWidget {
  final TransactionModel movimento;
  final Map<String, dynamic>? categoria;
  final Account? conto;
  final String? contoSelezionato;
  final VoidCallback onTap;
  final Future<bool> Function() onElimina;

  const _RigaMovimento({
    required this.movimento,
    required this.categoria,
    required this.conto,
    required this.contoSelezionato,
    required this.onTap,
    required this.onElimina,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final t = movimento;
    final trasferimento = t.transactionType == 'transfer';
    final daCategorizzare =
        !trasferimento && (t.needsReview || t.categoryId == null);

    // Un trasferimento visto dal conto che lo riceve è un'entrata.
    final inEntrata = t.transactionType == 'income' ||
        (trasferimento &&
            contoSelezionato != null &&
            contoSelezionato == t.transferAccountId);
    final inUscita = t.transactionType == 'expense' ||
        (trasferimento &&
            contoSelezionato != null &&
            contoSelezionato == t.accountId);

    final coloreTessera = trasferimento
        ? AppColors.primary
        : Fmt.hexColor(
            categoria?['color'] as String? ?? t.categoryColor,
            fallback: t.transactionType == 'income' ? p.positive : p.ink3,
          );
    final icona = trasferimento
        ? Icons.swap_horiz_rounded
        : categoria != null || t.categoryIcon != null
            ? CategoryIcons.of(categoria?['icon'] as String? ?? t.categoryIcon)
            : (t.transactionType == 'income'
                ? Icons.south_west_rounded
                : Icons.north_east_rounded);

    final etichetta = trasferimento
        ? 'Trasferimento'
        : daCategorizzare
            ? 'Da categorizzare'
            : (categoria?['name'] as String? ?? t.categoryName ?? 'Categoria');

    return Dismissible(
      key: ValueKey('tx_${t.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => onElimina(),
      background: Container(
        color: AppColors.negative,
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 22),
        child: const Icon(Icons.delete_outline_rounded, color: Colors.white),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              SavyIconTile(
                icon: icona,
                color: coloreTessera,
                size: 40,
                radius: 13,
                iconSize: 19,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            etichetta,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: daCategorizzare
                                  ? FontWeight.w700
                                  : FontWeight.w400,
                              color: daCategorizzare ? p.warn : p.ink3,
                            ),
                          ),
                        ),
                        if (conto != null) ...[
                          Container(
                            width: 3,
                            height: 3,
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                                color: p.ink3, shape: BoxShape.circle),
                          ),
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: conto!.displayColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              conto!.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11.5, color: p.ink3),
                            ),
                          ),
                        ],
                        // Da dove è arrivato: con banca, file e movimenti a
                        // mano sullo stesso conto, è l'unico modo di capire
                        // quale di due righe simili è quella vera.
                        if (t.source == 'bank' || t.source == 'file') ...[
                          const SizedBox(width: 6),
                          Tooltip(
                            message: t.source == 'bank'
                                ? 'Arrivato dalla banca'
                                : 'Importato da un estratto conto',
                            child: Icon(
                              t.source == 'bank'
                                  ? Icons.account_balance_rounded
                                  : Icons.description_outlined,
                              size: 12,
                              color: p.ink3,
                              semanticLabel: t.source == 'bank'
                                  ? 'dalla banca'
                                  : 'da estratto conto',
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                inEntrata
                    ? Fmt.euro(t.amount, signed: true)
                    : inUscita
                        ? Fmt.euro(-t.amount)
                        : Fmt.euro(t.amount),
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: inEntrata ? p.positive : (inUscita ? p.ink : p.ink2),
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SceltaCategoria extends StatelessWidget {
  static const nuova = '__nuova__';

  final TransactionModel movimento;
  final List<Map<String, dynamic>> categorie;

  const _SceltaCategoria({required this.movimento, required this.categorie});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final entrata = movimento.transactionType == 'income';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Categoria'),
        Text(
          '${movimento.description} · ${Fmt.euro(movimento.amount)}',
          style: TextStyle(fontSize: 13.5, color: p.ink2),
        ),
        const SizedBox(height: 14),
        if (categorie.isEmpty) ...[
          Text(
            'Non hai ancora categorie di ${entrata ? 'entrata' : 'spesa'}.',
            style: TextStyle(fontSize: 14.5, color: p.ink),
          ),
          const SizedBox(height: 16),
          SavyPrimaryButton(
            label: 'Crea una categoria',
            onPressed: () => Navigator.pop(context, nuova),
          ),
        ] else
          for (final c in categorie)
            InkWell(
              onTap: () => Navigator.pop(context, c['id'].toString()),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    SavyIconTile(
                      icon: CategoryIcons.of(c['icon'] as String?),
                      color: Fmt.hexColor(c['color'] as String?,
                          fallback: AppColors.primary),
                      size: 38,
                      radius: 12,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        c['name']?.toString() ?? 'Categoria',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    if (c['id'] == movimento.categoryId)
                      const Icon(Icons.check_rounded, color: AppColors.primary),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
