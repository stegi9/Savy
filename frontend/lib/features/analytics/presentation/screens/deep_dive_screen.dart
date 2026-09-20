import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/providers/report_filters.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../../reports/presentation/widgets/report_filters_bar.dart';
import '../widgets/cumulative_chart_widgets.dart';

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// Apre i movimenti di una categoria, come fa il report.
void _apriCategoria(BuildContext context, String? categoryId) =>
    context.push('/categories/${categoryId ?? 'none'}/movimenti');

/// Quale grafico si sta guardando.
enum _Vista { distribuzione, andamento, confronto }

/// Il report dettagliato: gli stessi numeri del report, guardati più da
/// vicino.
///
/// Usa la barra dei filtri del report, non una sua: prima aveva un
/// selettore con tre voci fisse — mese, tre mesi, anno in corso — e
/// ignorava sia il conto sia le categorie, quindi bastava passare da una
/// schermata all'altra per leggere due totali diversi senza capire
/// perché.
class DeepDiveScreen extends ConsumerStatefulWidget {
  const DeepDiveScreen({super.key});

  @override
  ConsumerState<DeepDiveScreen> createState() => _DeepDiveScreenState();
}

class _DeepDiveScreenState extends ConsumerState<DeepDiveScreen> {
  _Vista _vista = _Vista.distribuzione;

  @override
  Widget build(BuildContext context) {
    ref.watch(privacyProvider);
    final analisi = ref.watch(deepDiveProvider);
    final filtri = ref.watch(reportFiltersProvider);
    final conto = ref.watch(currentAccountProvider);

    Widget g(Widget w) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
          child: w,
        );

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(deepDiveProvider),
          child: ListView(
            padding: EdgeInsets.only(
              top: MediaQuery.paddingOf(context).top,
              bottom: savyBottomSpace(context),
            ),
            children: [
              g(const SavyTopBar(
                title: 'Report dettagliato',
                fallbackRoute: '/reports',
              )),
              g(SavyLargeTitle(
                title: filtri.etichetta,
                subtitle: conto?.name ?? 'tutti i conti',
              )),
              const ReportFiltersBar(),
              const SizedBox(height: 14),
              ...analisi.when(
                loading: () => const [SavyLoading()],
                error: (_, __) => [
                  SavyErrorState(
                      onRetry: () => ref.invalidate(deepDiveProvider))
                ],
                data: (risposta) {
                  final d = ((risposta['data'] as Map?) ?? const {})
                      .cast<String, dynamic>();
                  if (d.isEmpty) {
                    return [
                      g(const SavyEmptyState(
                        icon: Icons.insights_outlined,
                        title: 'Non c\'è ancora niente da analizzare',
                        message: 'Registra qualche movimento e torna qui.',
                      )),
                    ];
                  }

                  final categorie = ((d['categories_comparison'] as List?) ??
                          const [])
                      .whereType<Map>()
                      .map((c) => c.cast<String, dynamic>())
                      .where((c) => _num(c['current_amount']) > 0)
                      .toList()
                    ..sort((a, b) => _num(b['current_amount'])
                        .compareTo(_num(a['current_amount'])));

                  return [
                    g(_Numeri(dati: d, inCorso: filtri.inCorso)),
                    ..._sezioneRilievi(d, g),
                    g(const SavySectionLabel('Come guardarlo')),
                    g(SavySegmented<_Vista>(
                      value: _vista,
                      segments: const [
                        SavySegment(_Vista.distribuzione, 'Distribuzione'),
                        SavySegment(_Vista.andamento, 'Andamento'),
                        SavySegment(_Vista.confronto, 'Confronto'),
                      ],
                      onChanged: (v) => setState(() => _vista = v),
                    )),
                    const SizedBox(height: 14),
                    g(switch (_vista) {
                      _Vista.distribuzione =>
                        _Distribuzione(categorie: categorie),
                      _Vista.andamento =>
                        _Andamento(dati: d, inCorso: filtri.inCorso),
                      _Vista.confronto => _Confronto(
                          categorie: categorie,
                          periodoPrima: _intervallo(
                            d['previous_start_date'],
                            d['previous_end_date'],
                          ),
                        ),
                    }),
                    const SizedBox(height: 18),
                    Center(
                      child: SavyLink(
                        label: 'Torna al report',
                        onTap: () => context.go('/reports'),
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

  List<Widget> _sezioneRilievi(
      Map<String, dynamic> d, Widget Function(Widget) g) {
    final rilievi = ((d['ai_insights'] as List?) ?? const [])
        .whereType<Map>()
        .map((r) => r.cast<String, dynamic>())
        .toList();
    if (rilievi.isEmpty) return const [];

    return [
      g(SavySectionLabel(
        'Cosa salta all\'occhio',
        trailing: SavyLink(
          label: 'Chiedi al coach',
          fontSize: 13,
          onTap: () => context.go('/chat'),
        ),
      )),
      SizedBox(
        height: 132,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
          itemCount: rilievi.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (context, i) => _Rilievo(
            rilievo: rilievi[i],
            onTap: rilievi[i]['category_id'] == null
                ? null
                : () => _apriCategoria(
                    context, rilievi[i]['category_id'] as String?),
          ),
        ),
      ),
    ];
  }
}

/// «3 – 18 settembre 2026» da due date come le manda il server.
String? _intervallo(Object? dal, Object? al) {
  final d = DateTime.tryParse(dal?.toString() ?? '');
  final a = DateTime.tryParse(al?.toString() ?? '');
  if (d == null || a == null) return null;
  String due(int n) => n.toString().padLeft(2, '0');
  return '${due(d.day)}/${due(d.month)} – '
      '${due(a.day)}/${due(a.month)}/${a.year}';
}

// =============================================================================
// I NUMERI IN CIMA
// =============================================================================

class _Numeri extends StatelessWidget {
  final Map<String, dynamic> dati;
  final bool inCorso;

  const _Numeri({required this.dati, required this.inCorso});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final uscite = _num(dati['total_spent']);
    final entrate = _num(dati['total_income']);
    final bilancio = _num(dati['net_balance']);
    final ritmo = _num(dati['spending_velocity']);

    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: _Numero(
                etichetta: 'Uscite',
                valore: Fmt.euro(uscite),
                icona: Icons.arrow_upward_rounded,
                colore: p.negative,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Numero(
                etichetta: 'Entrate',
                valore: Fmt.euro(entrate),
                icona: Icons.arrow_downward_rounded,
                colore: p.positive,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _Numero(
                etichetta: 'Bilancio',
                valore: Fmt.euro(bilancio, signed: true),
                icona: bilancio >= 0
                    ? Icons.trending_up_rounded
                    : Icons.trending_down_rounded,
                colore: bilancio >= 0 ? p.positive : p.negative,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _Numero(
                etichetta: 'Ritmo di spesa',
                // Il ritmo è già una percentuale di scarto: zero significa
                // «come prima», e scriverlo con il segno lo rende leggibile
                // senza spiegazioni.
                valore: '${ritmo > 0 ? '+' : ritmo < 0 ? '−' : ''}'
                    '${ritmo.abs().toStringAsFixed(0)}%',
                icona: Icons.speed_rounded,
                colore: ritmo > 0 ? p.warn : p.positive,
                nota: ritmo.abs() < 1
                    ? 'come nel periodo prima'
                    : ritmo > 0
                        ? 'più veloce di prima'
                        : 'più lento di prima',
              ),
            ),
          ],
        ),
        if (inCorso && _num(dati['projected_end_of_month']) > uscite) ...[
          const SizedBox(height: 12),
          SavyCard(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Icon(Icons.flag_outlined, size: 18, color: p.warn),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Di questo passo il periodo si chiude a '
                    '${Fmt.euro(_num(dati['projected_end_of_month']))}.',
                    style:
                        TextStyle(fontSize: 13.5, height: 1.4, color: p.ink2),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Numero extends StatelessWidget {
  final String etichetta;
  final String valore;
  final IconData icona;
  final Color colore;
  final String? nota;

  const _Numero({
    required this.etichetta,
    required this.valore,
    required this.icona,
    required this.colore,
    this.nota,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return SavyCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SavyIconTile(
                icon: icona,
                color: colore,
                size: 28,
                radius: 9,
                iconSize: 15,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  etichetta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, color: p.ink3),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valore,
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.5,
                color: colore,
              ),
            ),
          ),
          if (nota != null) ...[
            const SizedBox(height: 3),
            Text(
              nota!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 11.5, color: p.ink3),
            ),
          ],
        ],
      ),
    );
  }
}

class _Rilievo extends StatelessWidget {
  final Map<String, dynamic> rilievo;
  final VoidCallback? onTap;

  const _Rilievo({required this.rilievo, this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final (colore, icona) = switch (rilievo['insight_type']) {
      'warning' => (p.warn, Icons.warning_amber_rounded),
      'success' => (p.positive, Icons.check_circle_outline_rounded),
      _ => (AppColors.primary, Icons.info_outline_rounded),
    };

    return SizedBox(
      width: 268,
      child: SavyCard(
        padding: const EdgeInsets.all(14),
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icona, size: 19, color: colore),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    rilievo['title']?.toString() ?? '',
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: colore,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Expanded(
              child: Text(
                rilievo['message']?.toString() ?? '',
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, height: 1.4, color: p.ink2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// I TRE MODI DI GUARDARLO
// =============================================================================

/// Una tessera per categoria, grande quanto la sua quota di spesa.
class _Distribuzione extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;

  const _Distribuzione({required this.categorie});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    if (categorie.isEmpty) return const _Niente();

    final totale =
        categorie.fold<double>(0, (s, c) => s + _num(c['current_amount']));

    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Dove sono andati i soldi',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: p.ink),
          ),
          const SizedBox(height: 3),
          Text(
            'Tocca una categoria per vederne i movimenti.',
            style: TextStyle(fontSize: 12.5, color: p.ink3),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final c in categorie)
                _Tessera(
                  categoria: c,
                  quota: totale > 0 ? _num(c['current_amount']) / totale : 0,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Tessera extends StatelessWidget {
  final Map<String, dynamic> categoria;
  final double quota;

  const _Tessera({required this.categoria, required this.quota});

  @override
  Widget build(BuildContext context) {
    final colore = Fmt.hexColor(categoria['color'] as String?);
    // Le tessere grandi prendono tutta la riga, le piccole si affiancano:
    // la dimensione dice la quota senza bisogno di leggerla.
    final larghezza =
        quota >= 0.4 ? double.infinity : _larghezzaTessera(context, quota);
    final anomalia = categoria['is_anomaly'] == true;
    final variazione = _num(categoria['change_percentage']);

    return SizedBox(
      width: larghezza,
      child: Material(
        color: colore,
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () =>
              _apriCategoria(context, categoria['category_id'] as String?),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        categoria['category_name']?.toString() ?? 'Categoria',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    if (anomalia)
                      Icon(
                        variazione > 0
                            ? Icons.trending_up_rounded
                            : Icons.trending_down_rounded,
                        size: 16,
                        color: Colors.white.withValues(alpha: 0.9),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Fmt.euro(_num(categoria['current_amount']), round: true),
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
                Text(
                  '${(quota * 100).round()}% delle uscite',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: Colors.white.withValues(alpha: 0.85),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La larghezza di una tessera che pesa [quota], entro la scheda.
///
/// Due colonne per le categorie medie, tre per le briciole: sotto una
/// certa larghezza l'importo non ci starebbe, e tutte le tessere
/// finirebbero a sembrare uguali comunque.
double _larghezzaTessera(BuildContext context, double quota) {
  final disponibile = MediaQuery.sizeOf(context).width - kSavyGutter * 2 - 36;
  return quota >= 0.15
      ? (disponibile - 10) / 2
      : math.max(96, (disponibile - 20) / 3);
}

/// La spesa che si accumula giorno per giorno, contro il periodo prima.
class _Andamento extends StatelessWidget {
  final Map<String, dynamic> dati;
  final bool inCorso;

  const _Andamento({required this.dati, required this.inCorso});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final attuale = ((dati['current_cumulative'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    if (attuale.isEmpty) return const _Niente();

    final precedente = ((dati['previous_cumulative'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    final proiezione = _num(dati['projected_end_of_month']);

    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Quanto si accumula, giorno per giorno',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: p.ink),
          ),
          const SizedBox(height: 3),
          Text(
            inCorso
                ? 'La linea tratteggiata è dove si arriva di questo passo.'
                : 'A confronto con il periodo di pari durata precedente.',
            style: TextStyle(fontSize: 12.5, color: p.ink3),
          ),
          const SizedBox(height: 16),
          CumulativeLineChartWidget(
            currentData: attuale,
            previousData: precedente,
            projected: proiezione,
            totalSpent: _num(dati['total_spent']),
            showProjection: inCorso && proiezione > 0,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 20,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              const LegendItem(
                color: AppColors.primary,
                label: 'Questo periodo',
                isArea: true,
              ),
              LegendItem(
                color: p.ink3,
                label: 'Periodo prima',
                isDashed: true,
              ),
              if (inCorso && proiezione > 0)
                const LegendItem(
                  color: AppColors.warning,
                  label: 'Proiezione',
                  isDashed: true,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Ogni categoria adesso e nel periodo prima, una barra sotto l'altra.
class _Confronto extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;
  final String? periodoPrima;

  const _Confronto({required this.categorie, this.periodoPrima});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    if (categorie.isEmpty) return const _Niente();

    final massimo = categorie.fold<double>(
      1,
      (m, c) => math.max(
        m,
        math.max(_num(c['current_amount']), _num(c['previous_amount'])),
      ),
    );

    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Categoria per categoria',
            style: TextStyle(
                fontSize: 16, fontWeight: FontWeight.w700, color: p.ink),
          ),
          const SizedBox(height: 3),
          Text(
            periodoPrima == null
                ? 'La barra chiara è il periodo precedente.'
                : 'La barra chiara è il periodo precedente ($periodoPrima).',
            style: TextStyle(fontSize: 12.5, color: p.ink3),
          ),
          const SizedBox(height: 16),
          for (var i = 0; i < categorie.length; i++) ...[
            if (i > 0) const SizedBox(height: 16),
            _RigaConfronto(categoria: categorie[i], massimo: massimo),
          ],
        ],
      ),
    );
  }
}

class _RigaConfronto extends StatelessWidget {
  final Map<String, dynamic> categoria;
  final double massimo;

  const _RigaConfronto({required this.categoria, required this.massimo});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final adesso = _num(categoria['current_amount']);
    final prima = _num(categoria['previous_amount']);
    final colore = Fmt.hexColor(categoria['color'] as String?);
    final variazione =
        prima > 0 ? ((adesso - prima) / prima * 100).round() : null;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _apriCategoria(context, categoria['category_id'] as String?),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  categoria['category_name']?.toString() ?? 'Categoria',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
              ),
              if (variazione != null && variazione != 0)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    '${variazione > 0 ? '+' : '−'}${variazione.abs()}%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: variazione > 0 ? p.negative : p.positive,
                    ),
                  ),
                ),
              Text(
                Fmt.euro(adesso),
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 7),
          SavyProgressBar(
            value: prima / massimo,
            height: 8,
            color: colore.withValues(alpha: 0.35),
          ),
          const SizedBox(height: 4),
          SavyProgressBar(
            value: adesso / massimo,
            height: 8,
            color: colore,
          ),
          const SizedBox(height: 4),
          Text(
            prima > 0 ? 'prima: ${Fmt.euro(prima)}' : 'prima: niente',
            style: TextStyle(fontSize: 11.5, color: p.ink3),
          ),
        ],
      ),
    );
  }
}

class _Niente extends StatelessWidget {
  const _Niente();

  @override
  Widget build(BuildContext context) {
    return const SavyEmptyState(
      icon: Icons.inbox_outlined,
      title: 'Niente da mostrare',
      message: 'In questo periodo non ci sono uscite da confrontare. '
          'Cambia periodo o filtri qui sopra.',
    );
  }
}
