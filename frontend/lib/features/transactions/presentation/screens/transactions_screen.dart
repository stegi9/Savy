import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/periodi.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../../accounts/presentation/widgets/account_selector.dart';
import '../../data/models/transaction_model.dart';
import '../widgets/new_transaction_sheet.dart';
import '../widgets/transaction_list.dart';

/// Movimenti raggruppati per giorno, con il filtro per conto e per mese.
class TransactionsScreen extends ConsumerStatefulWidget {
  /// Il filtro con cui aprire la lista, dall'indirizzo: «recenti» arriva
  /// dall'avviso dei movimenti nuovi della banca.
  final String? filtro;

  const TransactionsScreen({super.key, this.filtro});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _filter = 'all';

  /// Il mese mostrato, sempre il primo giorno; null per tutti i mesi.
  DateTime? _mese;

  static const _filtri = {
    'all': 'Tutti i movimenti',
    'recent': 'Arrivati di recente',
    'review': 'Da categorizzare',
    'income': 'Solo entrate',
    'expense': 'Solo uscite',
  };

  /// Quanto indietro guarda «Arrivati di recente». La banca conferma una
  /// spesa con la carta anche giorni dopo averla fatta, e il movimento entra
  /// con il giorno della spesa: nella lista per data finisce sotto quelli
  /// già visti.
  static const _recenti = Duration(days: 7);

  @override
  void initState() {
    super.initState();
    _applicaFiltro(widget.filtro);
  }

  @override
  void didUpdateWidget(TransactionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.filtro != oldWidget.filtro) _applicaFiltro(widget.filtro);
  }

  void _applicaFiltro(String? filtro) {
    if (filtro != 'recenti') return;
    _filter = 'recent';
    // Un movimento arrivato ora può essere del mese scorso.
    _mese = null;
  }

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
            '${_mese == null ? '' : ' · ${nomeMese(_mese!).toLowerCase()}'}'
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
                                IconButton(
                                  tooltip: 'Scegli il mese',
                                  onPressed: _scegliMese,
                                  icon: Icon(
                                    Icons.calendar_month_outlined,
                                    color: _mese == null
                                        ? p.ink2
                                        : AppColors.primary,
                                  ),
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
                            child: _vuoto(),
                          ),
                        ]
                      : _gruppi(movimenti, categorie, selezionato?.id,
                          conti.length > 1),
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

  Widget _vuoto() {
    if (_filter == 'recent') {
      return const SavyEmptyState(
        icon: Icons.inbox_outlined,
        title: 'Niente di nuovo',
        message: 'Nell\'ultima settimana non sono arrivati movimenti dalla '
            'banca o da un estratto conto.',
      );
    }
    if (_filter == 'review') {
      return const SavyEmptyState(
        icon: Icons.check_rounded,
        title: 'Tutto in ordine',
        message: 'Ogni movimento ha la sua categoria.',
      );
    }
    if (_mese != null) {
      return SavyEmptyState(
        icon: Icons.calendar_month_outlined,
        title: 'Nessun movimento',
        message: 'In ${nomeMese(_mese!).toLowerCase()} non c\'è niente che '
            'corrisponda. Tocca il calendario per cambiare mese.',
      );
    }
    return const SavyEmptyState(
      icon: Icons.receipt_long_outlined,
      title: 'Nessun movimento',
      message: 'Tocca «Nuova» per registrare la prima spesa o entrata.',
    );
  }

  bool _passaFiltro(TransactionModel t) {
    final mese = _mese;
    if (mese != null && !stessoMese(t.transactionDate, mese)) return false;
    switch (_filter) {
      case 'recent':
        // Conta quando è arrivato, non il giorno del movimento. Quelli
        // scritti a mano l'utente li conosce già.
        return t.source != 'manual' &&
            DateTime.now().difference(t.createdAt) < _recenti;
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

  Future<void> _scegliMese() async {
    final scelta = await showSavySheet<Object>(
      context,
      builder: (sheetContext) => _SceltaMese(selezionato: _mese),
    );
    if (!mounted || scelta == null) return;
    setState(() => _mese = scelta is DateTime ? scelta : null);
  }

  List<Widget> _gruppi(
    List<TransactionModel> movimenti,
    Map<String, Map<String, dynamic>> categorie,
    String? contoSelezionato,
    bool piuConti,
  ) {
    final gruppi = perGiorno(movimenti);
    final contiPerId = {
      for (final c in ref.read(activeAccountsProvider)) c.id: c,
    };

    return [
      SliverPadding(
        padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
        sliver: SliverList.builder(
          itemCount: gruppi.length,
          itemBuilder: (context, i) => TransactionDayGroup(
            giorno: gruppi[i].$1,
            movimenti: gruppi[i].$2,
            categorie: categorie,
            conti: piuConti ? contiPerId : const {},
            contoSelezionato: contoSelezionato,
            onTap: (t) => openEditTransaction(context, t),
            onElimina: (t) => eliminaMovimento(context, ref, t),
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
}

/// Elenco dei mesi da cui scegliere, più «Tutti i mesi».
class _SceltaMese extends StatelessWidget {
  /// Esito per «Tutti i mesi»: null vorrebbe dire foglio chiuso senza scelta.
  static const tutti = 'tutti';

  final DateTime? selezionato;

  const _SceltaMese({required this.selezionato});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    Widget voce(String etichetta, Object valore, bool scelta) => InkWell(
          onTap: () => Navigator.pop(context, valore),
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    etichetta,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: scelta ? FontWeight.w700 : FontWeight.w500,
                      color: scelta ? AppColors.primary : p.ink,
                    ),
                  ),
                ),
                if (scelta)
                  const Icon(Icons.check_rounded, color: AppColors.primary),
              ],
            ),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Mese'),
        voce('Tutti i mesi', tutti, selezionato == null),
        for (final m in mesiDisponibili())
          voce(
            '${Fmt.capitalize(Fmt.month(m.month))} ${m.year}',
            m,
            selezionato != null && stessoMese(m, selezionato!),
          ),
      ],
    );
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
