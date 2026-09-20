import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/providers/report_filters.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/periodi.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../../accounts/presentation/widgets/account_selector.dart';
import '../../../transactions/data/models/transaction_model.dart';
import '../../../transactions/presentation/widgets/new_transaction_sheet.dart';
import '../../../transactions/presentation/widgets/transaction_list.dart';

/// I movimenti di una categoria in un periodo a scelta.
///
/// Si arriva toccando una categoria, dall'elenco o dal report. Il periodo
/// parte dal mese del report, così i numeri sono quelli appena visti.
class CategoryTransactionsScreen extends ConsumerStatefulWidget {
  /// L'identificativo della categoria, o «none» per i movimenti senza.
  final String categoryId;

  const CategoryTransactionsScreen({super.key, required this.categoryId});

  @override
  ConsumerState<CategoryTransactionsScreen> createState() =>
      _CategoryTransactionsScreenState();
}

/// Scorciatoie per il periodo.
enum _Scorciatoia { questoMese, meseScorso, treMesi, tutto, date }

class _CategoryTransactionsScreenState
    extends ConsumerState<CategoryTransactionsScreen> {
  late Periodo _periodo;
  _Scorciatoia? _scorciatoia;

  @override
  void initState() {
    super.initState();
    // Si parte dal periodo del report, da cui quasi sempre si arriva.
    _periodo = ref.read(reportPeriodProvider);
    _scorciatoia = stessoMese(_periodo.dal, DateTime.now())
        ? _Scorciatoia.questoMese
        : null;
  }

  Periodo _periodoPer(_Scorciatoia s) {
    final oggi = DateTime.now();
    final mese = inizioMese(oggi);
    DateTime nonPrima(DateTime d) =>
        d.isBefore(kMovimentiDal) ? kMovimentiDal : d;
    return switch (s) {
      _Scorciatoia.questoMese => meseIntero(mese),
      _Scorciatoia.meseScorso =>
        meseIntero(nonPrima(DateTime(mese.year, mese.month - 1))),
      _Scorciatoia.treMesi => (
          dal: nonPrima(DateTime(mese.year, mese.month - 2)),
          al: fineMese(mese),
        ),
      _Scorciatoia.tutto => (dal: kMovimentiDal, al: fineMese(mese)),
      _Scorciatoia.date => _periodo,
    };
  }

  Future<void> _scegli(_Scorciatoia s) async {
    if (s != _Scorciatoia.date) {
      setState(() {
        _scorciatoia = s;
        _periodo = _periodoPer(s);
      });
      return;
    }
    final adesso = DateTime.now();
    final ultimo = DateTime(adesso.year + 1, 12, 31);
    final scelta = await showDateRangePicker(
      context: context,
      firstDate: kMovimentiDal,
      lastDate: ultimo,
      initialDateRange: DateTimeRange(
        start:
            _periodo.dal.isBefore(kMovimentiDal) ? kMovimentiDal : _periodo.dal,
        end: _periodo.al.isAfter(ultimo) ? ultimo : _periodo.al,
      ),
      helpText: 'Scegli il periodo',
      saveText: 'Fatto',
    );
    if (scelta == null || !mounted) return;
    setState(() {
      _scorciatoia = _Scorciatoia.date;
      _periodo = (dal: scelta.start, al: scelta.end);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(privacyProvider);
    final p = context.savy;
    final senzaCategoria = widget.categoryId == 'none';
    final categorie = {
      for (final c in (ref.watch(categoriesProvider).valueOrNull ?? const [])
          .whereType<Map>())
        if (c['id'] != null) c['id'].toString(): c.cast<String, dynamic>(),
    };
    final categoria = categorie[widget.categoryId];
    final nome = senzaCategoria
        ? 'Da categorizzare'
        : categoria?['name']?.toString() ?? 'Categoria';
    final entrata = categoria?['category_type'] == 'income';
    final colore = senzaCategoria
        ? p.ink3
        : Fmt.hexColor(categoria?['color'] as String?,
            fallback: AppColors.primary);
    final conti = ref.watch(activeAccountsProvider);
    final conto = ref.watch(currentAccountProvider);

    final movimentiAsync = ref.watch(categoryTransactionsProvider((
      categoryId: widget.categoryId,
      dal: _periodo.dal,
      al: _periodo.al,
    )));
    final movimenti = (movimentiAsync.valueOrNull ?? const [])
        .whereType<Map>()
        .map((t) => TransactionModel.fromJson(t.cast<String, dynamic>()))
        .toList();

    var uscite = 0.0;
    var entrate = 0.0;
    for (final t in movimenti) {
      if (t.transactionType == 'income') entrate += t.amount;
      if (t.transactionType == 'expense') uscite += t.amount;
    }
    final totale = entrata ? entrate : uscite;
    final budget = _num(categoria?['budget_monthly']);
    // Il budget è mensile: confrontarlo con un periodo diverso da un mese
    // intero darebbe un numero senza senso.
    final meseSolo = _periodo.dal.day == 1 &&
        stessoMese(_periodo.dal, _periodo.al) &&
        _periodo.al.day == fineMese(_periodo.al).day;

    Widget g(Widget w) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
          child: w,
        );

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(categoryTransactionsProvider),
          child: ListView(
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top,
              bottom: savyBottomSpace(context),
            ),
            children: [
              g(SavyTopBar(title: nome, fallbackRoute: '/categories')),
              g(SavyCard(
                radius: 24,
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SavyIconTile(
                          icon: senzaCategoria
                              ? Icons.help_outline_rounded
                              : CategoryIcons.of(categoria?['icon'] as String?),
                          color: colore,
                          size: 46,
                          radius: 15,
                          iconSize: 23,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                entrata ? 'INCASSATO' : 'SPESO',
                                style: TextStyle(
                                  fontSize: 12,
                                  letterSpacing: 0.8,
                                  color: p.ink3,
                                ),
                              ),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  movimentiAsync.hasValue
                                      ? Fmt.euro(totale)
                                      : '…',
                                  style: TextStyle(
                                    fontSize: 28,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -1,
                                    color: p.ink,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures()
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '${movimenti.length} '
                      '${movimenti.length == 1 ? 'movimento' : 'movimenti'} · '
                      '${etichettaPeriodo(_periodo)}'
                      '${conto == null ? '' : ' · ${conto.name}'}',
                      style: TextStyle(fontSize: 12.5, color: p.ink2),
                    ),
                    if (senzaCategoria && entrate > 0)
                      Text(
                        'Più ${Fmt.euro(entrate)} di entrate da categorizzare',
                        style: TextStyle(fontSize: 12.5, color: p.ink2),
                      ),
                    if (!entrata && budget > 0 && meseSolo) ...[
                      const SizedBox(height: 12),
                      SavyProgressBar(
                        value: uscite / budget,
                        color: uscite > budget ? p.negative : colore,
                      ),
                      const SizedBox(height: 5),
                      Text(
                        uscite > budget
                            ? 'Sforato di ${Fmt.euro(uscite - budget)} sul '
                                'budget di ${Fmt.euro(budget, round: true)}'
                            : 'Restano ${Fmt.euro(budget - uscite)} del '
                                'budget di ${Fmt.euro(budget, round: true)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: uscite > budget ? p.negative : p.ink3,
                        ),
                      ),
                    ],
                  ],
                ),
              )),
              g(const SavySectionLabel('Periodo')),
              g(Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (s, etichetta) in const [
                    (_Scorciatoia.questoMese, 'Questo mese'),
                    (_Scorciatoia.meseScorso, 'Mese scorso'),
                    (_Scorciatoia.treMesi, 'Ultimi 3 mesi'),
                    (_Scorciatoia.tutto, 'Tutto'),
                  ])
                    SavyFilterPill(
                      label: etichetta,
                      selected: _scorciatoia == s,
                      onTap: () => _scegli(s),
                    ),
                  SavyFilterPill(
                    label: _scorciatoia == null ||
                            _scorciatoia == _Scorciatoia.date
                        ? etichettaPeriodo(_periodo)
                        : 'Scegli le date',
                    selected: _scorciatoia == null ||
                        _scorciatoia == _Scorciatoia.date,
                    onTap: () => _scegli(_Scorciatoia.date),
                  ),
                ],
              )),
              if (conti.length > 1) ...[
                const SizedBox(height: 14),
                const AccountFilterBar(),
              ],
              ...movimentiAsync.when(
                loading: () => const [
                  Padding(padding: EdgeInsets.all(40), child: SavyLoading()),
                ],
                error: (_, __) => [
                  g(SavyErrorState(
                    onRetry: () => ref.invalidate(categoryTransactionsProvider),
                  )),
                ],
                data: (_) => movimenti.isEmpty
                    ? [
                        g(SavyEmptyState(
                          icon: Icons.receipt_long_outlined,
                          title: 'Nessun movimento',
                          message: 'In questo periodo «$nome» non ha '
                              'movimenti. Prova un periodo più lungo.',
                        )),
                      ]
                    : [
                        for (final (giorno, delGiorno) in perGiorno(movimenti))
                          g(TransactionDayGroup(
                            giorno: giorno,
                            movimenti: delGiorno,
                            categorie: categorie,
                            conti: conti.length > 1
                                ? {for (final c in conti) c.id: c}
                                : const {},
                            contoSelezionato: conto?.id,
                            onTap: (t) => openEditTransaction(context, t),
                            onElimina: (t) => eliminaMovimento(context, ref, t),
                          )),
                      ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
