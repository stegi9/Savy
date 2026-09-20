import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/providers/report_filters.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/periodi.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../widgets/report_filters_bar.dart';

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// «3 – 18 settembre 2026» da due date come le manda il server.
String? _intervallo(Object? dal, Object? al) {
  final d = DateTime.tryParse(dal?.toString() ?? '');
  final a = DateTime.tryParse(al?.toString() ?? '');
  if (d == null || a == null) return null;
  return etichettaPeriodo((dal: d, al: a));
}

/// Apre i movimenti di una categoria del report; «none» per quelli senza.
void _apriCategoria(BuildContext context, Map<String, dynamic> c) =>
    context.push('/categories/${c['category_id'] ?? 'none'}/movimenti');

/// Report di un mese: dove vanno i soldi e come stanno i budget.
class SpendingReportScreen extends ConsumerWidget {
  const SpendingReportScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(privacyProvider);
    final reportAsync = ref.watch(spendingReportProvider);
    final conto = ref.watch(currentAccountProvider);
    final filtri = ref.watch(reportFiltersProvider);

    Widget g(Widget w) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
          child: w,
        );

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(spendingReportProvider);
            ref.invalidate(deepDiveProvider);
          },
          child: ListView(
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top,
              bottom: savyBottomSpace(context),
            ),
            children: [
              g(SavyLargeTitle(
                title: 'Report spese',
                subtitle:
                    '${filtri.etichetta} · ${conto?.name ?? 'tutti i conti'}',
              )),
              // I filtri stanno fuori dall'area che si aggiorna, così
              // restano fermi mentre i dati sotto vengono ricaricati.
              const ReportFiltersBar(),
              const SizedBox(height: 14),
              ...reportAsync.when(
                loading: () => const [SavyLoading()],
                error: (_, __) => [
                  SavyErrorState(
                      onRetry: () => ref.invalidate(spendingReportProvider)),
                ],
                data: (dati) {
                  final report = (dati['data'] as Map?) ?? const {};
                  final categorie = ((report['categories'] as List?) ??
                          const [])
                      .whereType<Map>()
                      .map((c) => c.cast<String, dynamic>())
                      .where((c) => _num(c['total_spent']) > 0)
                      .toList()
                    ..sort((a, b) => _num(b['total_spent'])
                        .compareTo(_num(a['total_spent'])));

                  if (categorie.isEmpty) {
                    return [
                      g(SavyEmptyState(
                        icon: Icons.pie_chart_outline_rounded,
                        title: 'Nessuna spesa registrata',
                        message: filtri.inCorso
                            ? 'Quando registri le prime uscite del periodo, '
                                'qui trovi dove vanno i soldi.'
                            : 'In ${filtri.etichetta.toLowerCase()} non ci '
                                'sono uscite'
                                '${filtri.categorie.isEmpty ? '' : ' nelle categorie scelte'}'
                                '. Cambia periodo o filtri qui sopra.',
                      )),
                    ];
                  }

                  final totale = _num(report['total_spent']);
                  return [
                    g(_Ciambella(categorie: categorie, totale: totale)),
                    g(const SavySectionLabel('Per categoria')),
                    g(_ElencoCategorie(categorie: categorie)),
                    g(const SavySectionLabel('Speso vs budget')),
                    g(_BudgetCategorie(categorie: categorie)),
                    // Il confronto col periodo precedente vale per ogni
                    // periodo scelto, non più solo per il mese in corso:
                    // l'analisi ora riceve le stesse date del report.
                    g(const _ConfrontoPeriodo()),
                    if (conto == null) g(const _ConfrontoConti()),
                    const SizedBox(height: 16),
                    g(_NotaCoach(categorie: categorie, totale: totale)),
                    const SizedBox(height: 8),
                    Center(
                      child: SavyLink(
                        label: 'Report dettagliato',
                        onTap: () => context.push('/analytics/deep-dive'),
                      ),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Color _colore(Map<String, dynamic> c, int i) => Fmt.hexColor(
      c['color'] as String?,
      fallback: AppColors.categoryColors[i % AppColors.categoryColors.length],
    );

class _Ciambella extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;
  final double totale;

  const _Ciambella({required this.categorie, required this.totale});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final somma =
        categorie.fold<double>(0, (s, c) => s + _num(c['total_spent']));

    return SavyCard(
      radius: 26,
      padding: const EdgeInsets.all(20),
      child: Row(
        children: [
          SizedBox(
            width: 136,
            height: 136,
            child: Stack(
              alignment: Alignment.center,
              children: [
                PieChart(
                  PieChartData(
                    startDegreeOffset: -90,
                    sectionsSpace: 2,
                    centerSpaceRadius: 42,
                    borderData: FlBorderData(show: false),
                    sections: [
                      for (var i = 0; i < categorie.length; i++)
                        PieChartSectionData(
                          value: _num(categorie[i]['total_spent']),
                          color: _colore(categorie[i], i),
                          radius: 26,
                          showTitle: false,
                        ),
                    ],
                  ),
                ),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'TOTALE',
                      style: TextStyle(
                        fontSize: 10.5,
                        letterSpacing: 0.6,
                        color: p.ink3,
                      ),
                    ),
                    SizedBox(
                      width: 80,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          Fmt.euro(totale),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Column(
              children: [
                for (var i = 0; i < math.min(6, categorie.length); i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Container(
                          width: 10,
                          height: 10,
                          decoration: BoxDecoration(
                            color: _colore(categorie[i], i),
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            categorie[i]['category_name']?.toString() ??
                                'Altro',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, color: p.ink),
                          ),
                        ),
                        Text(
                          somma > 0
                              ? '${(_num(categorie[i]['total_spent']) / somma * 100).round()}%'
                              : '—',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.ink2,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Ogni categoria del mese con quanto si è speso: toccandola si vedono i
/// suoi movimenti.
class _ElencoCategorie extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;

  const _ElencoCategorie({required this.categorie});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        children: [
          for (var i = 0; i < categorie.length; i++) ...[
            if (i > 0)
              Divider(height: 1, indent: 16, endIndent: 16, color: p.stroke),
            InkWell(
              key: ValueKey('report_categoria_$i'),
              onTap: () => _apriCategoria(context, categorie[i]),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: _colore(categorie[i], i),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        categorie[i]['category_name']?.toString() ?? 'Altro',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    Text(
                      '${(categorie[i]['transaction_count'] as num?)?.toInt() ?? 0} mov.',
                      style: TextStyle(fontSize: 12, color: p.ink3),
                    ),
                    const SizedBox(width: 10),
                    Text(
                      Fmt.euro(_num(categorie[i]['total_spent'])),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Icon(Icons.chevron_right_rounded, size: 20, color: p.ink3),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BudgetCategorie extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;

  const _BudgetCategorie({required this.categorie});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final conBudget = [
      for (var i = 0; i < categorie.length; i++)
        if (_num(categorie[i]['budget_monthly']) > 0) (categorie[i], i),
    ];

    if (conBudget.isEmpty) {
      return SavyCard(
        radius: 24,
        padding: const EdgeInsets.all(18),
        child: Text(
          'Nessuna categoria ha un budget. Impostalo da Impostazioni › '
          'Categorie per sapere quando stai esagerando.',
          style: TextStyle(fontSize: 13.5, height: 1.45, color: p.ink2),
        ),
      );
    }

    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          for (final (c, i) in conBudget) ...[
            if (c != conBudget.first.$1) const SizedBox(height: 15),
            Builder(builder: (context) {
              final speso = _num(c['total_spent']);
              final budget = _num(c['budget_monthly']);
              final sforato = speso > budget;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _apriCategoria(context, c),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Expanded(
                          child: Text(
                            c['category_name']?.toString() ?? 'Categoria',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                        ),
                        Text(
                          Fmt.euro(speso),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '/ ${Fmt.euro(budget)}',
                          style: TextStyle(fontSize: 12, color: p.ink3),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SavyProgressBar(
                      value: speso / budget,
                      height: 10,
                      color: sforato ? p.negative : _colore(c, i),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      sforato
                          ? 'Sforato di ${Fmt.euro(speso - budget)}'
                          : 'Restano ${Fmt.euro(budget - speso)}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: sforato ? p.negative : p.ink3,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

/// La spesa del periodo scelto contro quella del periodo prima.
///
/// I numeri vengono dal report dettagliato, che ora riceve le stesse date
/// e gli stessi filtri di questa schermata: il confronto vale per il mese
/// in corso come per un anno passato o un intervallo scelto a mano, dove
/// «il periodo prima» è la finestra di pari durata che finisce il giorno
/// precedente.
class _ConfrontoPeriodo extends ConsumerWidget {
  const _ConfrontoPeriodo();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final filtri = ref.watch(reportFiltersProvider);
    final dati = ref.watch(deepDiveProvider).valueOrNull;
    final d = dati?['data'] as Map?;
    if (d == null) return const SizedBox.shrink();

    final attuale = _num(d['total_spent']);
    final precedente = _num(d['previous_total_spent']);
    final proiezione = _num(d['projected_end_of_month']);
    final massimo = math.max(1.0, math.max(attuale, precedente));
    final variazione = precedente > 0
        ? ((attuale - precedente) / precedente * 100).round()
        : null;

    Widget barra(String etichetta, double valore, Color colore) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(
            children: [
              SizedBox(
                width: 64,
                child: Text(
                  etichetta,
                  style: TextStyle(fontSize: 12, color: p.ink3),
                ),
              ),
              Expanded(
                child: SavyProgressBar(
                  value: valore / massimo,
                  color: colore,
                  height: 12,
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 84,
                child: Text(
                  Fmt.euro(valore),
                  textAlign: TextAlign.right,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: p.ink2,
                  ),
                ),
              ),
            ],
          ),
        );

    final dalAl = _intervallo(d['previous_start_date'], d['previous_end_date']);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySectionLabel('Rispetto al periodo precedente'),
        SavyCard(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    Fmt.euro(attuale),
                    style: TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.7,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      // Su un periodo chiuso «finora» sarebbe falso: quel
                      // numero è il totale, non un parziale.
                      filtri.inCorso ? 'finora' : 'in totale',
                      style: TextStyle(fontSize: 12.5, color: p.ink2),
                    ),
                  ),
                  if (variazione != null)
                    Text(
                      '${variazione > 0 ? '+' : variazione < 0 ? '−' : ''}'
                      '${variazione.abs()}%',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: variazione > 0 ? p.negative : p.positive,
                      ),
                    ),
                ],
              ),
              barra('Prima', precedente,
                  AppColors.primary.withValues(alpha: 0.3)),
              barra('Adesso', attuale, AppColors.primary),
              if (dalAl != null) ...[
                const SizedBox(height: 10),
                Text(
                  'Il periodo prima è $dalAl.',
                  style: TextStyle(fontSize: 12, color: p.ink3),
                ),
              ],
              // Una proiezione su un periodo già chiuso non proietta
              // niente: coincide con il totale, e dirlo sarebbe rumore.
              if (proiezione > 0 && filtri.inCorso) ...[
                const SizedBox(height: 8),
                Text(
                  'Di questo passo arrivi a ${Fmt.euro(proiezione)} a fine '
                  'periodo.',
                  style: TextStyle(fontSize: 12.5, color: p.ink3),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// Il report di un singolo conto nel periodo scelto, per il confronto
/// affiancato. Segue i filtri come tutto il resto della schermata.
final accountReportProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, accountId) async {
  final filtri = ref.watch(reportFiltersProvider);
  final dati = await ref.read(apiClientProvider).getSpendingReport(
        accountId: accountId,
        startDate: filtri.periodo.dal,
        endDate: filtri.periodo.al,
        categoryIds: filtri.categorieRichieste,
      );
  return ((dati['data'] as Map?) ?? const {}).cast<String, dynamic>();
});

/// I conti uno accanto all'altro: quanto è uscito e quanto è entrato da
/// ognuno nel mese. Il filtro in alto mostra un conto alla volta; qui si
/// vedono insieme, che era l'altra metà della richiesta.
class _ConfrontoConti extends ConsumerWidget {
  const _ConfrontoConti();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final conti = ref.watch(activeAccountsProvider);
    if (conti.length < 2) return const SizedBox.shrink();

    final report = {
      for (final c in conti)
        c.id: ref.watch(accountReportProvider(c.id)).valueOrNull,
    };
    final caricato = report.values.whereType<Map>().length;
    double speso(String id) => _num(report[id]?['total_spent']);
    double entrate(String id) => _num(report[id]?['total_income']);
    final massimo = conti.fold<double>(
      1,
      (m, c) => math.max(m, math.max(speso(c.id), entrate(c.id))),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySectionLabel('Conti a confronto'),
        SavyCard(
          radius: 24,
          padding: const EdgeInsets.all(18),
          child: caricato == 0
              ? const SavyLoading()
              : Column(
                  children: [
                    for (var i = 0; i < conti.length; i++) ...[
                      if (i > 0) const SizedBox(height: 14),
                      InkWell(
                        borderRadius: BorderRadius.circular(12),
                        onTap: () => ref
                            .read(selectedAccountProvider.notifier)
                            .state = conti[i].id,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: conti[i].displayColor,
                                    borderRadius: BorderRadius.circular(3),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    conti[i].name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.ink,
                                    ),
                                  ),
                                ),
                                Text(
                                  report[conti[i].id] == null
                                      ? '…'
                                      : Fmt.euro(
                                          entrate(conti[i].id) -
                                              speso(conti[i].id),
                                          signed: true),
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: entrate(conti[i].id) >=
                                            speso(conti[i].id)
                                        ? p.positive
                                        : p.negative,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 7),
                            _Barra(
                              etichetta: 'uscite',
                              valore: speso(conti[i].id),
                              massimo: massimo,
                              colore: conti[i].displayColor,
                            ),
                            const SizedBox(height: 4),
                            _Barra(
                              etichetta: 'entrate',
                              valore: entrate(conti[i].id),
                              massimo: massimo,
                              colore: p.positive.withValues(alpha: 0.7),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(
                      'Tocca un conto per vedere solo i suoi numeri.',
                      style: TextStyle(fontSize: 12, color: p.ink3),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _Barra extends StatelessWidget {
  final String etichetta;
  final double valore;
  final double massimo;
  final Color colore;

  const _Barra({
    required this.etichetta,
    required this.valore,
    required this.massimo,
    required this.colore,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Row(
      children: [
        SizedBox(
          width: 52,
          child:
              Text(etichetta, style: TextStyle(fontSize: 11.5, color: p.ink3)),
        ),
        Expanded(
          child: SavyProgressBar(
            value: massimo > 0 ? valore / massimo : 0,
            color: colore,
            height: 9,
          ),
        ),
        const SizedBox(width: 10),
        SizedBox(
          width: 80,
          child: Text(
            Fmt.euro(valore),
            textAlign: TextAlign.right,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: p.ink2,
            ),
          ),
        ),
      ],
    );
  }
}

class _NotaCoach extends ConsumerWidget {
  final List<Map<String, dynamic>> categorie;
  final double totale;

  const _NotaCoach({
    required this.categorie,
    required this.totale,
  });

  String _nota(FiltriReport filtri) {
    // I budget sono mensili: confrontarli con la spesa di un anno o di
    // una settimana direbbe sempre la stessa cosa, e sarebbe sbagliata.
    final budgetConfrontabile = filtri.modo == ModoPeriodo.mese;
    final sforate = <Map<String, dynamic>>[
      if (budgetConfrontabile)
        for (final c in categorie)
          if (_num(c['budget_monthly']) > 0 &&
              _num(c['total_spent']) > _num(c['budget_monthly']))
            c,
    ]..sort((a, b) => (_num(b['total_spent']) - _num(b['budget_monthly']))
        .compareTo(_num(a['total_spent']) - _num(a['budget_monthly'])));

    if (sforate.isNotEmpty) {
      final c = sforate.first;
      final altre = sforate.length - 1;
      return '${c['category_name']} ha sforato il budget di '
          '${Fmt.euro(_num(c['total_spent']) - _num(c['budget_monthly']))}.'
          '${altre > 0 ? ' Anche ${altre == 1 ? 'un\'altra categoria è' : 'altre $altre categorie sono'} oltre il limite.' : ''}'
          ' Chiedi al coach come rientrare.';
    }

    final prima = categorie.first;
    final quota =
        totale > 0 ? (_num(prima['total_spent']) / totale * 100).round() : 0;
    final conBudget = budgetConfrontabile &&
        categorie.any((c) => _num(c['budget_monthly']) > 0);
    return 'La voce più pesante di ${filtri.etichetta.toLowerCase()} è '
        '${prima['category_name']}, con il $quota% delle spese. '
        '${conBudget ? 'Tutte le categorie con un budget sono nei limiti.' : 'Imposta un budget per sapere quando stai esagerando.'}';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filtri = ref.watch(reportFiltersProvider);
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.primaryAccent, AppColors.primary],
        ),
        boxShadow: SavyPalette.glow(AppColors.primaryAccent),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'NOTA DEL COACH',
            style: TextStyle(
              fontSize: 12,
              letterSpacing: 0.8,
              color: Color(0xD9FFFFFF),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            _nota(filtri),
            style: const TextStyle(
              fontSize: 14.5,
              height: 1.45,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 12),
          Material(
            color: const Color(0x33FFFFFF),
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => context.go('/chat'),
              child: const Padding(
                padding: EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Text(
                  'Chiedi al coach',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
