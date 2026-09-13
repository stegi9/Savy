import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../theme/app_colors.dart';
import '../theme/savy_palette.dart';
import 'app_update_gate.dart';
import 'savy_widgets.dart';

enum SavyTab { home, movimenti, report, coach, impostazioni }

/// Contenitore delle schermate principali, con la barra di navigazione
/// flottante in basso.
///
/// La barra sta sopra il contenuto, che le scorre dietro: per questo il
/// corpo si estende fino in fondo e riceve l'altezza della barra come
/// margine inferiore, da usare con [savyBottomSpace].
class SavyShell extends StatelessWidget {
  final Widget child;
  final String location;

  const SavyShell({super.key, required this.child, required this.location});

  static SavyTab tabFor(String path) {
    if (path.startsWith('/transactions')) return SavyTab.movimenti;
    if (path.startsWith('/reports') || path.startsWith('/analytics')) {
      return SavyTab.report;
    }
    if (path.startsWith('/chat')) return SavyTab.coach;
    if (path.startsWith('/settings') || path.startsWith('/categories')) {
      return SavyTab.impostazioni;
    }
    return SavyTab.home;
  }

  @override
  Widget build(BuildContext context) {
    // Con la tastiera aperta la barra non serve e ruberebbe spazio al campo
    // in cui si sta scrivendo.
    final tastiera = MediaQuery.viewInsetsOf(context).bottom > 0;

    return Scaffold(
      extendBody: true,
      backgroundColor: context.savy.background,
      body: AppUpdateGate(child: child),
      bottomNavigationBar:
          tastiera ? null : SavyBottomNav(current: tabFor(location)),
    );
  }
}

class _Voce {
  final SavyTab tab;
  final String label;
  final IconData icon;
  final String route;

  const _Voce(this.tab, this.label, this.icon, this.route);
}

class SavyBottomNav extends StatelessWidget {
  final SavyTab current;

  const SavyBottomNav({super.key, required this.current});

  static const _voci = [
    _Voce(SavyTab.home, 'Home', Icons.home_outlined, '/dashboard'),
    _Voce(SavyTab.movimenti, 'Movimenti', Icons.format_list_bulleted_rounded,
        '/transactions'),
    _Voce(SavyTab.report, 'Report', Icons.bar_chart_rounded, '/reports'),
    _Voce(SavyTab.coach, 'Coach', Icons.chat_bubble_outline_rounded, '/chat'),
    _Voce(
        SavyTab.impostazioni, 'Impostazioni', Icons.tune_rounded, '/settings'),
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final scuro = Theme.of(context).brightness == Brightness.dark;
    final indice = _voci.indexWhere((v) => v.tab == current);

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 398),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: scuro
                        ? const Color(0x66000000)
                        : const Color(0x2E0A1428),
                    blurRadius: 34,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: SavyGlass(
                borderRadius: BorderRadius.circular(999),
                blur: 24,
                border: Border.all(color: p.stroke),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                  child: Stack(
                    children: [
                      // La pillola scivola sotto la voce scelta: è il
                      // movimento che fa capire che la barra ha risposto.
                      // Positioned.fill: non partecipa alla misura dello
                      // Stack, che prende l'altezza dalla riga delle voci.
                      // Senza, l'Align si allargava a tutto lo schermo.
                      Positioned.fill(
                        child: AnimatedAlign(
                          duration: const Duration(milliseconds: 260),
                          curve: Curves.easeOutCubic,
                          alignment: Alignment(
                            _voci.length == 1
                                ? 0
                                : -1 + 2 * indice / (_voci.length - 1),
                            0,
                          ),
                          child: FractionallySizedBox(
                            widthFactor: 1 / _voci.length,
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color:
                                    AppColors.primary.withValues(alpha: 0.13),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          for (final v in _voci)
                            Expanded(
                              child: _VoceBarra(
                                voce: v,
                                attiva: v.tab == current,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _VoceBarra extends StatelessWidget {
  final _Voce voce;
  final bool attiva;

  const _VoceBarra({required this.voce, required this.attiva});

  @override
  Widget build(BuildContext context) {
    final colore = attiva ? AppColors.primary : context.savy.ink3;
    return Semantics(
      button: true,
      selected: attiva,
      label: voce.label,
      excludeSemantics: true,
      child: InkResponse(
        onTap: attiva ? null : () => context.go(voce.route),
        radius: 32,
        child: SizedBox(
          height: 48,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedScale(
                scale: attiva ? 1.12 : 1,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutBack,
                child: Icon(voce.icon, size: 23, color: colore),
              ),
              const SizedBox(height: 3),
              Text(
                voce.label,
                maxLines: 1,
                overflow: TextOverflow.fade,
                softWrap: false,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: colore,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
