import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/providers/report_filters.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_reorder_sheet.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../widgets/edit_category_sheet.dart';

/// Categorie di spesa e di entrata, con budget e quanto resta.
class CategoriesScreen extends ConsumerStatefulWidget {
  const CategoriesScreen({super.key});

  @override
  ConsumerState<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends ConsumerState<CategoriesScreen> {
  String _tipo = 'expense';

  @override
  Widget build(BuildContext context) {
    ref.watch(privacyProvider);
    final p = context.savy;
    final categorieAsync = ref.watch(categoriesProvider);
    // Speso del mese per categoria, dal report.
    final report =
        (ref.watch(spendingReportProvider).valueOrNull?['data'] as Map?) ??
            const {};
    final statistiche = <String, Map>{
      for (final r
          in ((report['categories'] as List?) ?? const []).whereType<Map>())
        if (r['category_id'] != null) r['category_id'].toString(): r,
    };
    // Il periodo è quello scelto nel report: i numeri sono gli stessi.
    final mese = ref.watch(reportFiltersProvider).etichetta.toLowerCase();

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            kSavyGutter,
            MediaQuery.paddingOf(context).top,
            kSavyGutter,
            savyBottomSpace(context),
          ),
          children: [
            SavyTopBar(
              title: 'Categorie',
              fallbackRoute: '/settings',
              action: SavyCircleButton(
                icon: Icons.swap_vert_rounded,
                tooltip: 'Ordina',
                onTap: _ordina,
              ),
            ),
            SavyCard(
              color: AppColors.primary,
              border: Border.all(color: Colors.transparent),
              shadow: SavyPalette.glow(AppColors.primary, alpha: 0.32),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
              onTap: _nuova,
              child: Row(
                children: [
                  const SavyIconTile(
                    icon: Icons.add_rounded,
                    color: Color(0x38FFFFFF),
                    size: 36,
                    radius: 12,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Nuova categoria',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Icona, colore e budget mensile',
                          style:
                              TextStyle(color: Color(0xD9FFFFFF), fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded,
                      color: Colors.white.withValues(alpha: 0.9)),
                ],
              ),
            ),
            const SizedBox(height: 18),
            SavySegmented<String>(
              value: _tipo,
              segments: const [
                SavySegment('expense', 'Spese'),
                SavySegment('income', 'Entrate'),
              ],
              onChanged: (v) => setState(() => _tipo = v),
            ),
            const SizedBox(height: 16),
            ...categorieAsync.when(
              loading: () => const [SavyLoading()],
              error: (_, __) => [
                SavyErrorState(
                    onRetry: () => ref.invalidate(categoriesProvider)),
              ],
              data: (tutte) {
                final elenco = tutte
                    .whereType<Map>()
                    .map((c) => c.cast<String, dynamic>())
                    .where((c) => (c['category_type'] ?? 'expense') == _tipo)
                    .toList(growable: false);

                if (elenco.isEmpty) {
                  return [
                    SavyEmptyState(
                      icon: Icons.grid_view_rounded,
                      title: _tipo == 'expense'
                          ? 'Nessuna categoria di spesa'
                          : 'Nessuna categoria di entrata',
                      message: 'Crea la prima per tenere d\'occhio dove vanno '
                          'e da dove arrivano i soldi.',
                    ),
                  ];
                }

                var totale = 0.0;
                var budgetTotale = 0.0;
                for (final c in elenco) {
                  totale += _num(statistiche[c['id']]?['total_spent']);
                  budgetTotale += _num(c['budget_monthly']);
                }

                return [
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${elenco.length} categorie · $mese',
                            style: TextStyle(fontSize: 13, color: p.ink2),
                          ),
                        ),
                        Text(
                          _tipo == 'income'
                              ? '${Fmt.euro(totale)} incassati'
                              : budgetTotale > 0
                                  ? '${Fmt.euro(totale)} / ${Fmt.euro(budgetTotale)}'
                                  : '${Fmt.euro(totale)} spesi',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.ink2,
                          ),
                        ),
                      ],
                    ),
                  ),
                  for (final c in elenco)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: _SchedaCategoria(
                        categoria: c,
                        statistica: statistiche[c['id']],
                        onTap: () =>
                            context.push('/categories/${c['id']}/movimenti'),
                        onAzioni: () => _azioni(c),
                      ),
                    ),
                ];
              },
            ),
          ],
        ),
      ),
    );
  }

  /// Riordina le categorie del tipo mostrato: spese ed entrate non si
  /// vedono mai nello stesso elenco, e mescolarle confonderebbe.
  Future<void> _ordina() async {
    final elenco = (ref.read(categoriesProvider).valueOrNull ?? const [])
        .whereType<Map>()
        .where((c) => (c['category_type'] ?? 'expense') == _tipo)
        .toList(growable: false);
    if (elenco.length < 2) {
      savySnack(context, 'Servono almeno due categorie da ordinare');
      return;
    }

    final ids = await showSavyReorderSheet(
      context,
      title: _tipo == 'expense'
          ? 'Ordina le categorie di spesa'
          : 'Ordina le categorie di entrata',
      items: [
        for (final c in elenco)
          SavyReorderItem(
            id: c['id'].toString(),
            label: c['name']?.toString() ?? 'Categoria',
            icon: CategoryIcons.of(c['icon'] as String?),
            color: Fmt.hexColor(c['color'] as String?,
                fallback: AppColors.primary),
          ),
      ],
    );
    if (ids == null || !mounted) return;

    try {
      await ref.read(apiClientProvider).reorderCategories(ids);
      ref.invalidate(categoriesProvider);
      if (mounted) savySnack(context, 'Ordine salvato');
    } catch (e) {
      if (mounted) savySnack(context, savyErrorMessage(e), error: true);
    }
  }

  Future<void> _nuova() async {
    final creata = await context.push<bool>('/categories/new?tipo=$_tipo');
    if (creata == true) ref.invalidate(categoriesProvider);
  }

  Future<void> _azioni(Map<String, dynamic> categoria) async {
    final scelta = await showSavySheet<String>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SavySheetHeader(title: categoria['name']?.toString() ?? 'Categoria'),
          SavySheetAction(
            icon: Icons.edit_outlined,
            label: 'Modifica',
            onTap: () => Navigator.pop(sheetContext, 'modifica'),
          ),
          SavySheetAction(
            icon: Icons.delete_outline_rounded,
            label: 'Elimina categoria',
            color: AppColors.negative,
            onTap: () => Navigator.pop(sheetContext, 'elimina'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (scelta) {
      case 'modifica':
        await _modifica(categoria);
      case 'elimina':
        await _elimina(categoria['id'].toString());
    }
  }

  Future<void> _modifica(Map<String, dynamic> categoria) async {
    final tutte =
        (ref.read(categoriesProvider).valueOrNull ?? const []).whereType<Map>();
    final usati = {
      for (final c in tutte)
        if (c['id'] != categoria['id'] && c['color'] is String)
          (c['color'] as String).toUpperCase(),
    };
    final salvata = await showSavySheet<bool>(
      context,
      builder: (_) =>
          EditCategorySheet(categoria: categoria, coloriUsati: usati),
    );
    if (salvata == true && mounted) savySnack(context, 'Categoria aggiornata');
  }

  Future<void> _elimina(String id) async {
    final conferma = await savyConfirm(
      context,
      title: 'Eliminare la categoria?',
      message: 'I movimenti associati non vengono eliminati: tornano da '
          'categorizzare.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!conferma) return;

    try {
      await ref.read(apiClientProvider).deleteCategory(id);
      ref.invalidate(categoriesProvider);
      ref.invalidate(spendingReportProvider);
      if (mounted) savySnack(context, 'Categoria eliminata');
    } catch (e) {
      if (mounted) savySnack(context, savyErrorMessage(e), error: true);
    }
  }
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

class _SchedaCategoria extends StatelessWidget {
  final Map<String, dynamic> categoria;
  final Map? statistica;

  /// Apre i movimenti della categoria.
  final VoidCallback onTap;

  /// Modifica ed eliminazione.
  final VoidCallback onAzioni;

  const _SchedaCategoria({
    required this.categoria,
    required this.statistica,
    required this.onTap,
    required this.onAzioni,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final colore = Fmt.hexColor(categoria['color'] as String?,
        fallback: AppColors.primary);
    final spesa = (categoria['category_type'] ?? 'expense') == 'expense';
    final budget = _num(categoria['budget_monthly']);
    final speso = _num(statistica?['total_spent']);
    final movimenti = (statistica?['transaction_count'] as num?)?.toInt() ?? 0;
    final conBudget = spesa && budget > 0;
    final sforato = conBudget && speso > budget;

    final dettaglio = conBudget
        ? '$movimenti movimenti · budget ${Fmt.euro(budget, round: true)}'
        : spesa
            ? '$movimenti movimenti · nessun budget'
            : 'Entrata';

    final (nota, tono) = conBudget
        ? sforato
            ? ('Sforato di ${Fmt.euro(speso - budget)}', p.negative)
            : ('Restano ${Fmt.euro(budget - speso)}', p.positive)
        : (spesa ? 'Senza budget' : '', p.ink3);

    return SavyCard(
      padding: const EdgeInsets.all(14),
      onTap: onTap,
      child: Column(
        children: [
          Row(
            children: [
              SavyIconTile(
                icon: CategoryIcons.of(categoria['icon'] as String?),
                color: colore,
                size: 42,
                radius: 14,
                iconSize: 21,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      categoria['name']?.toString() ?? 'Categoria',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                    Text(dettaglio,
                        style: TextStyle(fontSize: 12, color: p.ink3)),
                  ],
                ),
              ),
              if (spesa)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      Fmt.euro(speso),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    if (nota.isNotEmpty)
                      Text(
                        nota,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: tono,
                        ),
                      ),
                  ],
                ),
              IconButton(
                tooltip: 'Modifica o elimina',
                onPressed: onAzioni,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.more_horiz_rounded, color: p.ink3),
              ),
            ],
          ),
          if (conBudget) ...[
            const SizedBox(height: 11),
            SavyProgressBar(
              value: speso / budget,
              color: sforato ? p.negative : colore,
            ),
          ],
        ],
      ),
    );
  }
}
