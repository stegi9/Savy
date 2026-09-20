import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/report_filters.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/periodi.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/widgets/account_selector.dart';

/// I filtri del report: quando, quale conto, quali categorie.
///
/// Sta in un widget suo perché la usano due schermate — il report e
/// l'analisi approfondita — che devono guardare lo stesso periodo. Due
/// barre diverse sarebbero tornate a essere due idee diverse di «adesso».
class ReportFiltersBar extends ConsumerWidget {
  /// Chiamata dopo ogni cambio, per rileggere i dati.
  final VoidCallback? onChanged;

  const ReportFiltersBar({super.key, this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final filtri = ref.watch(reportFiltersProvider);
    final notifier = ref.read(reportFiltersProvider.notifier);

    void cambiato() => onChanged?.call();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
          child: SavySegmented<ModoPeriodo>(
            value: filtri.modo,
            segments: const [
              SavySegment(ModoPeriodo.mese, 'Mese'),
              SavySegment(ModoPeriodo.anno, 'Anno'),
              SavySegment(ModoPeriodo.intervallo, 'Date'),
            ],
            onChanged: (modo) {
              notifier.modo(modo);
              cambiato();
            },
          ),
        ),
        const SizedBox(height: 10),
        switch (filtri.modo) {
          ModoPeriodo.mese => _Pillole(
              etichette: [
                for (final m in mesiDisponibili()) (nomeMese(m), m),
              ],
              scelto: (m) => stessoMese(m, filtri.mese),
              onTap: (m) {
                notifier.mese(m);
                cambiato();
              },
            ),
          ModoPeriodo.anno => _Pillole(
              etichette: [
                for (final a in anniDisponibili()) ('$a', a),
              ],
              scelto: (a) => a == filtri.anno,
              onTap: (a) {
                notifier.anno(a);
                cambiato();
              },
            ),
          ModoPeriodo.intervallo => _SceltaIntervallo(onChanged: onChanged),
        },
        const SizedBox(height: 10),
        AccountFilterBar(onChanged: (_) => cambiato()),
        const SizedBox(height: 10),
        _FiltroCategorie(onChanged: onChanged),
      ],
    );
  }
}

/// Una riga di pillole scorrevole, per i mesi o per gli anni.
class _Pillole<T> extends StatelessWidget {
  final List<(String, T)> etichette;
  final bool Function(T) scelto;
  final void Function(T) onTap;

  const _Pillole({
    required this.etichette,
    required this.scelto,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
        itemCount: etichette.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final (testo, valore) = etichette[i];
          return SavyFilterPill(
            label: testo,
            selected: scelto(valore),
            onTap: () => onTap(valore),
          );
        },
      ),
    );
  }
}

/// «Dal … al …», con il calendario per cambiarlo.
class _SceltaIntervallo extends ConsumerWidget {
  final VoidCallback? onChanged;

  const _SceltaIntervallo({this.onChanged});

  Future<void> _scegli(BuildContext context, WidgetRef ref) async {
    final filtri = ref.read(reportFiltersProvider);
    final oggi = DateTime.now();
    final scelto = await showDateRangePicker(
      context: context,
      // Prima di questo giorno non ci sono movimenti da nessuna parte:
      // proporre date più vecchie prometterebbe risultati che non
      // arriveranno mai.
      firstDate: kMovimentiDal,
      lastDate: DateTime(oggi.year, 12, 31),
      initialDateRange: DateTimeRange(
        start: filtri.periodo.dal.isBefore(kMovimentiDal)
            ? kMovimentiDal
            : filtri.periodo.dal,
        end: filtri.periodo.al,
      ),
      helpText: 'Periodo del report',
      saveText: 'Fatto',
    );
    if (scelto == null) return;
    ref
        .read(reportFiltersProvider.notifier)
        .intervallo((dal: scelto.start, al: scelto.end));
    onChanged?.call();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final filtri = ref.watch(reportFiltersProvider);
    final giorni = filtri.periodo.al.difference(filtri.periodo.dal).inDays + 1;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
      child: SavyCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
        onTap: () => _scegli(context, ref),
        child: Row(
          children: [
            Icon(Icons.date_range_rounded, size: 19, color: p.ink2),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    etichettaPeriodo(filtri.periodo),
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                      color: p.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    giorni == 1 ? 'un giorno' : '$giorni giorni',
                    style: TextStyle(fontSize: 12.5, color: p.ink3),
                  ),
                ],
              ),
            ),
            const Text(
              'Cambia',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

/// Quante categorie si stanno guardando, e il foglio per sceglierle.
class _FiltroCategorie extends ConsumerWidget {
  final VoidCallback? onChanged;

  const _FiltroCategorie({this.onChanged});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final filtri = ref.watch(reportFiltersProvider);
    final quante = filtri.categorie.length;

    Future<void> apri() async {
      await showSavySheet<void>(
        context,
        builder: (_) => const _FoglioCategorie(),
        scrollable: false,
      );
      onChanged?.call();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
      child: Row(
        children: [
          SavyFilterPill(
            label: quante == 0
                ? 'Tutte le categorie'
                : quante == 1
                    ? '1 categoria'
                    : '$quante categorie',
            selected: quante > 0,
            onTap: apri,
          ),
          const Spacer(),
          if (quante > 0)
            SavyLink(
              label: 'Azzera',
              fontSize: 13.5,
              color: p.ink3,
              onTap: () {
                ref.read(reportFiltersProvider.notifier).categorie(const {});
                onChanged?.call();
              },
            ),
        ],
      ),
    );
  }
}

class _FoglioCategorie extends ConsumerWidget {
  const _FoglioCategorie();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final filtri = ref.watch(reportFiltersProvider);
    final notifier = ref.read(reportFiltersProvider.notifier);
    final categorie = ref.watch(categoriesProvider).valueOrNull ?? const [];
    final spese = categorie
        .whereType<Map>()
        .map((c) => c.cast<String, dynamic>())
        .where((c) => (c['category_type'] ?? 'expense') != 'income')
        .toList();

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.7,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Quali categorie',
                  style: TextStyle(
                      fontSize: 20, fontWeight: FontWeight.w700, color: p.ink),
                ),
              ),
              if (filtri.categorie.isNotEmpty)
                SavyLink(
                  label: 'Tutte',
                  onTap: () => notifier.categorie(const {}),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Senza nessuna scelta il report le conta tutte. Il filtro vale '
            'sulle uscite: le entrate restano intere, perché le loro '
            'categorie sono altre.',
            style: TextStyle(fontSize: 13, height: 1.45, color: p.ink3),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: ListView(
              children: [
                for (final c in spese)
                  _VoceCategoria(
                    nome: c['name']?.toString() ?? 'Categoria',
                    colore: Fmt.hexColor(c['color'] as String?),
                    scelta: filtri.categorie.contains(c['id']),
                    onTap: () => notifier.alterna(c['id'].toString()),
                  ),
                // I movimenti senza categoria sono una voce del report
                // come le altre, e spesso sono proprio quelli che si
                // vogliono guardare da soli.
                _VoceCategoria(
                  nome: 'Senza categoria',
                  colore: p.ink3,
                  scelta: filtri.categorie.contains('none'),
                  onTap: () => notifier.alterna('none'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          SavyPrimaryButton(
            label: 'Fatto',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }
}

class _VoceCategoria extends StatelessWidget {
  final String nome;
  final Color colore;
  final bool scelta;
  final VoidCallback onTap;

  const _VoceCategoria({
    required this.nome,
    required this.colore,
    required this.scelta,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 11),
        child: Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: colore,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                nome,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: scelta ? FontWeight.w700 : FontWeight.w500,
                  color: p.ink,
                ),
              ),
            ),
            Icon(
              scelta ? Icons.check_circle_rounded : Icons.circle_outlined,
              size: 22,
              color: scelta ? AppColors.primary : p.ink3,
            ),
          ],
        ),
      ),
    );
  }
}
