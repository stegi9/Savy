import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/preferences_provider.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/bill_schedule.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_reorder_sheet.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/data/models/account_model.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../../transactions/presentation/widgets/new_transaction_sheet.dart';

/// Home: patrimonio, conti, spese del mese e bollette in arrivo.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dati = ref.watch(dashboardDataProvider);

    return Scaffold(
      body: SavyBackground(
        child: dati.when(
          data: (d) => _Contenuto(dati: d),
          loading: () => const SavyLoading(),
          error: (_, __) => SavyErrorState(
            onRetry: () => ref.invalidate(dashboardDataProvider),
          ),
        ),
      ),
    );
  }
}

double _num(dynamic v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

class _Contenuto extends ConsumerWidget {
  final Map<String, dynamic> dati;

  const _Contenuto({required this.dati});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(privacyProvider);
    final profilo = (dati['profile'] as Map?) ?? const {};
    final settings = (dati['settings'] as Map?) ?? const {};
    final nome = (profilo['full_name'] as String?)?.trim() ?? '';
    final report = ((dati['report'] as Map?)?['data'] as Map?) ?? const {};
    final speso = _num(report['total_spent']);
    final entrate = _num(report['total_income']);

    final categorie = ((report['categories'] as List?) ?? const [])
        .whereType<Map>()
        .map((c) => c.cast<String, dynamic>())
        .where((c) => _num(c['total_spent']) > 0)
        .toList()
      ..sort(
          (a, b) => _num(b['total_spent']).compareTo(_num(a['total_spent'])));

    final bollette = ((dati['bills'] as List?) ?? const [])
        .whereType<Map>()
        .map((b) => BillDue.of(b.cast<String, dynamic>()))
        .toList()
      ..sort((a, b) => a.days.compareTo(b.days));

    final conti = ref.watch(activeAccountsProvider);
    final totale = ref.watch(accountsProvider).valueOrNull?.totalBalance ?? 0;
    final adesso = DateTime.now();
    final mese = Fmt.month(adesso.month);

    Widget g(Widget w) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: kSavyGutter),
          child: w,
        );

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(dashboardDataProvider);
        await ref.read(accountsProvider.notifier).refresh();
      },
      child: ListView(
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top,
          bottom: savyBottomSpace(context),
        ),
        children: [
          g(_Intestazione(nome: nome, oggi: adesso)),
          g(_SchedaPatrimonio(
            totale: totale,
            conti: conti.length,
            saldoMese: entrate - speso,
            mese: mese,
          )),
          // Gli avvisi di budget si possono spegnere dalle impostazioni.
          if ((settings['budget_notifications'] as bool? ?? true) &&
              conti.isEmpty == false)
            g(_AvvisoBudget(
              categorie: categorie,
              speso: speso,
              budgetMensile: _num(settings['monthly_budget']),
            )),
          const SizedBox(height: 26),
          g(SavySectionHeader(
            title: 'I tuoi conti',
            actionLabel: 'Gestisci',
            onAction: () => context.push('/accounts'),
            secondaryLabel: conti.length > 1 ? 'Ordina' : null,
            onSecondary: () => _ordinaConti(context, ref, conti),
          )),
          const SizedBox(height: 6),
          // Fuori dal margine laterale, così lo scorrimento arriva fino al
          // bordo dello schermo.
          _StrisciaConti(conti: conti),
          const SizedBox(height: 18),
          g(_SchedaSpese(categorie: categorie, speso: speso, mese: mese)),
          const SizedBox(height: 16),
          g(IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: _AzioneRapida(
                    principale: true,
                    icona: Icons.add_rounded,
                    titolo: 'Nuova spesa',
                    sottotitolo: 'Registrala in pochi secondi',
                    onTap: () => openNewTransaction(context),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _AzioneRapida(
                    icona: Icons.chat_bubble_outline_rounded,
                    titolo: 'Coach AI',
                    sottotitolo: 'Chiedi un consiglio',
                    onTap: () => context.go('/chat'),
                  ),
                ),
              ],
            ),
          )),
          if (bollette.isNotEmpty) ...[
            const SizedBox(height: 16),
            g(_SchedaBollette(bollette: bollette)),
          ],
        ],
      ),
    );
  }
}

class _Intestazione extends ConsumerWidget {
  final String nome;
  final DateTime oggi;

  const _Intestazione({required this.nome, required this.oggi});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final scuro = Theme.of(context).brightness == Brightness.dark;
    final nascosti = ref.watch(privacyProvider);
    final primoNome = nome.split(RegExp(r'\s+')).first;

    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 22, 0, 18),
      child: Row(
        children: [
          SavyAvatar(name: nome),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  Fmt.longDate(oggi),
                  style: TextStyle(
                    fontSize: 12,
                    color: p.ink2,
                    letterSpacing: 0.2,
                  ),
                ),
                Text(
                  primoNome.isEmpty ? 'Ciao' : 'Ciao, $primoNome',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: p.ink,
                  ),
                ),
              ],
            ),
          ),
          SavyCircleButton(
            icon: nascosti
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined,
            size: 38,
            tooltip: nascosti ? 'Mostra gli importi' : 'Nascondi gli importi',
            onTap: () => ref.read(privacyProvider.notifier).toggle(),
          ),
          const SizedBox(width: 8),
          SavyCircleButton(
            icon: scuro ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            size: 38,
            tooltip: scuro ? 'Passa al tema chiaro' : 'Passa al tema scuro',
            onTap: () => ref
                .read(preferencesProvider.notifier)
                .setThemeMode(scuro ? ThemeMode.light : ThemeMode.dark),
          ),
        ],
      ),
    );
  }
}

class _SchedaPatrimonio extends StatelessWidget {
  final double totale;
  final int conti;
  final double saldoMese;
  final String mese;

  const _SchedaPatrimonio({
    required this.totale,
    required this.conti,
    required this.saldoMese,
    required this.mese,
  });

  @override
  Widget build(BuildContext context) {
    const bianco = Colors.white;
    const biancoTenue = Color(0xD9FFFFFF);
    final raggio = BorderRadius.circular(26);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: raggio,
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF0A84FF), Color(0xFF0066CC), Color(0xFF5556FD)],
          stops: [0, 0.6, 1],
        ),
        boxShadow: const [
          BoxShadow(
            color: Color(0x520A66CC),
            blurRadius: 40,
            offset: Offset(0, 18),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: raggio,
        child: Stack(
          children: [
            Positioned(
              top: -60,
              right: -40,
              child: Container(
                width: 190,
                height: 190,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Color(0x24FFFFFF),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'PATRIMONIO TOTALE',
                          style: TextStyle(
                            color: biancoTenue,
                            fontSize: 12.5,
                            letterSpacing: 0.8,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: const Color(0x33FFFFFF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          conti == 1 ? '1 conto' : '$conti conti',
                          style: const TextStyle(color: bianco, fontSize: 11),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      Fmt.euro(totale),
                      style: const TextStyle(
                        color: bianco,
                        fontSize: 40,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -1.4,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 6,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 11, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0x2EFFFFFF),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              saldoMese < 0
                                  ? Icons.south_rounded
                                  : Icons.north_rounded,
                              size: 14,
                              color: bianco,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              Fmt.euro(saldoMese, signed: true),
                              style: const TextStyle(
                                color: bianco,
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Text(
                        'saldo di $mese',
                        style:
                            const TextStyle(color: biancoTenue, fontSize: 12.5),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Avviso quando una categoria, o il budget del mese, è oltre l'80%.
///
/// Compare solo se c'è qualcosa da dire: una scheda «tutto ok» a ogni
/// apertura diventerebbe rumore, e l'avviso vero passerebbe inosservato.
class _AvvisoBudget extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;
  final double speso;
  final double budgetMensile;

  const _AvvisoBudget({
    required this.categorie,
    required this.speso,
    required this.budgetMensile,
  });

  static const double soglia = 0.8;

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final voci = <(String, double)>[];
    if (budgetMensile > 0 && speso / budgetMensile >= soglia) {
      voci.add(('Budget del mese', speso / budgetMensile));
    }
    for (final c in categorie) {
      final budget = _num(c['budget_monthly']);
      final quota = budget > 0 ? _num(c['total_spent']) / budget : 0.0;
      if (quota >= soglia) {
        voci.add((c['category_name']?.toString() ?? 'Categoria', quota));
      }
    }
    if (voci.isEmpty) return const SizedBox.shrink();
    voci.sort((a, b) => b.$2.compareTo(a.$2));

    final sforate = voci.where((v) => v.$2 >= 1).length;
    final colore = sforate > 0 ? p.negative : p.warn;

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SavyCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        border: Border.all(color: colore.withValues(alpha: 0.35)),
        color: colore.withValues(alpha: 0.08),
        shadow: const [],
        onTap: () => context.push('/categories'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  sforate > 0
                      ? Icons.error_outline_rounded
                      : Icons.warning_amber_rounded,
                  size: 18,
                  color: colore,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    sforate > 0
                        ? (sforate == 1
                            ? 'Un budget sforato'
                            : '$sforate budget sforati')
                        : 'Budget quasi esaurito',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: colore,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right_rounded, size: 18, color: p.ink3),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                for (final (nome, quota) in voci.take(4))
                  SavyBadge(
                    text: '$nome ${(quota * 100).round()}%',
                    color: quota >= 1 ? p.negative : p.warn,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _ordinaConti(
    BuildContext context, WidgetRef ref, List<Account> conti) async {
  final ids = await showSavyReorderSheet(
    context,
    title: 'Ordina i conti',
    items: [
      for (final c in conti)
        SavyReorderItem(
          id: c.id,
          label: c.name,
          icon: c.displayIcon,
          color: c.displayColor,
        ),
    ],
  );
  if (ids == null) return;
  try {
    await ref.read(accountsProvider.notifier).riordina(ids);
  } catch (e) {
    if (context.mounted) savySnack(context, savyErrorMessage(e), error: true);
  }
}

class _StrisciaConti extends StatelessWidget {
  final List<Account> conti;

  const _StrisciaConti({required this.conti});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 160,
      child: ListView(
        scrollDirection: Axis.horizontal,
        clipBehavior: Clip.none,
        padding: const EdgeInsets.fromLTRB(kSavyGutter, 6, kSavyGutter, 10),
        children: [
          for (final c in conti)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SizedBox(width: 158, child: _SchedaConto(conto: c)),
            ),
          SizedBox(
            width: 132,
            child: SavyDashedButton(
              vertical: true,
              title: 'Aggiungi\nconto',
              subtitle: 'Banca, carta o contanti',
              onTap: () => context.push('/accounts?nuovo=1'),
            ),
          ),
        ],
      ),
    );
  }
}

class _SchedaConto extends StatelessWidget {
  final Account conto;

  const _SchedaConto({required this.conto});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return SavyCard(
      glass: true,
      padding: const EdgeInsets.all(14),
      onTap: () => context.push('/accounts'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SavyIconTile(
            icon: conto.displayIcon,
            color: conto.displayColor,
            size: 34,
            radius: 11,
            iconSize: 17,
          ),
          const Spacer(),
          Text(
            conto.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          Text(
            conto.typeLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: p.ink3),
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              Fmt.euro(conto.currentBalance),
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                // Un saldo negativo si riconosce dal colore, non solo dal
                // segno meno, che a colpo d'occhio sfugge.
                color: conto.currentBalance < 0 ? p.negative : p.ink,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SchedaSpese extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;
  final double speso;
  final String mese;

  const _SchedaSpese({
    required this.categorie,
    required this.speso,
    required this.mese,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final mostrate = categorie.take(6).toList(growable: false);
    Color colore(int i) => Fmt.hexColor(
          mostrate[i]['color'] as String?,
          fallback:
              AppColors.categoryColors[i % AppColors.categoryColors.length],
        );

    return SavyCard(
      glass: true,
      radius: 24,
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Spese di $mese',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: p.ink,
                  ),
                ),
              ),
              SavyLink(label: 'Report', onTap: () => context.go('/reports')),
            ],
          ),
          Text(
            Fmt.euro(speso),
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.9,
              color: p.ink,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          if (mostrate.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Nessuna spesa registrata questo mese.',
                style: TextStyle(fontSize: 13.5, color: p.ink2),
              ),
            )
          else ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 12,
                child: Row(
                  children: [
                    for (var i = 0; i < mostrate.length; i++)
                      Expanded(
                        flex: math.max(1,
                            (_num(mostrate[i]['total_spent']) * 100).round()),
                        child: Container(
                          margin: EdgeInsets.only(
                              right: i == mostrate.length - 1 ? 0 : 2),
                          color: colore(i),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, vincoli) {
                final larghezza = (vincoli.maxWidth - 14) / 2;
                return Wrap(
                  spacing: 14,
                  runSpacing: 10,
                  children: [
                    for (var i = 0; i < mostrate.length; i++)
                      SizedBox(
                        width: larghezza,
                        child: Row(
                          children: [
                            Container(
                              width: 9,
                              height: 9,
                              decoration: BoxDecoration(
                                color: colore(i),
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                mostrate[i]['category_name']?.toString() ??
                                    'Altro',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 13, color: p.ink),
                              ),
                            ),
                            Text(
                              Fmt.euro(_num(mostrate[i]['total_spent'])),
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.ink2,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}

class _AzioneRapida extends StatelessWidget {
  final bool principale;
  final IconData icona;
  final String titolo;
  final String sottotitolo;
  final VoidCallback onTap;

  const _AzioneRapida({
    required this.icona,
    required this.titolo,
    required this.sottotitolo,
    required this.onTap,
    this.principale = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return SavyCard(
      onTap: onTap,
      padding: const EdgeInsets.all(16),
      color: principale ? AppColors.primary : null,
      border: principale ? Border.all(color: Colors.transparent) : null,
      shadow: principale ? SavyPalette.glow(AppColors.primary) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            icona,
            size: 22,
            color: principale ? Colors.white : AppColors.primaryAccent,
          ),
          const SizedBox(height: 14),
          Text(
            titolo,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: principale ? Colors.white : p.ink,
            ),
          ),
          Text(
            sottotitolo,
            style: TextStyle(
              fontSize: 11.5,
              color: principale ? const Color(0xD1FFFFFF) : p.ink3,
            ),
          ),
        ],
      ),
    );
  }
}

class _SchedaBollette extends StatelessWidget {
  final List<BillDue> bollette;

  const _SchedaBollette({required this.bollette});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final entroSette = bollette.where((b) => b.days <= 7).length;

    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      onTap: () => context.push('/bills'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration:
                    BoxDecoration(color: p.warn, shape: BoxShape.circle),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Bollette in scadenza',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: p.ink,
                  ),
                ),
              ),
              if (entroSette > 0)
                SavyBadge(text: '$entroSette entro 7 giorni', color: p.warn),
            ],
          ),
          const SizedBox(height: 12),
          for (final b in bollette.take(3))
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                children: [
                  _GiornoMese(data: b.date),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          b.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                        Text(
                          '${b.style.label} · ${b.countdown.toLowerCase()}',
                          style: TextStyle(fontSize: 11.5, color: p.ink3),
                        ),
                      ],
                    ),
                  ),
                  Text(
                    Fmt.euro(b.amount),
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: p.ink,
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 2),
          const Text(
            'Vedi tutte le bollette →',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tessera con giorno e mese abbreviato.
class _GiornoMese extends StatelessWidget {
  final DateTime data;

  const _GiornoMese({required this.data});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: p.chip,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(
            '${data.day}',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              height: 1,
              color: p.ink,
            ),
          ),
          Text(
            Fmt.monthShort(data.month).toUpperCase(),
            style: TextStyle(fontSize: 8.5, height: 1.3, color: p.ink3),
          ),
        ],
      ),
    );
  }
}
