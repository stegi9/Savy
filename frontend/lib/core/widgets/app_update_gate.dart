import 'package:flutter/material.dart';

import '../services/app_update_service.dart';
import '../theme/app_colors.dart';
import '../theme/savy_palette.dart';
import 'savy_widgets.dart';

/// Controlla una volta per avvio se esiste una versione più recente
/// dell'APK e, se sì, la propone in un foglio dal basso.
class AppUpdateGate extends StatefulWidget {
  final Widget child;

  const AppUpdateGate({super.key, required this.child});

  /// Una sola verifica per processo: la schermata che ospita il controllo
  /// viene ricostruita a ogni cambio di scheda.
  static bool _giaControllato = false;

  @override
  State<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends State<AppUpdateGate> {
  @override
  void initState() {
    super.initState();
    if (AppUpdateGate._giaControllato || !AppUpdateService.supported) return;
    AppUpdateGate._giaControllato = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _controlla());
  }

  Future<void> _controlla() async {
    final servizio = AppUpdateService();
    final aggiornamento = await servizio.check();
    if (aggiornamento == null || !mounted) return;
    await showSavySheet<void>(
      context,
      scrollable: false,
      builder: (_) => _FoglioAggiornamento(
        aggiornamento: aggiornamento,
        servizio: servizio,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class _FoglioAggiornamento extends StatefulWidget {
  final AppUpdate aggiornamento;
  final AppUpdateService servizio;

  const _FoglioAggiornamento({
    required this.aggiornamento,
    required this.servizio,
  });

  @override
  State<_FoglioAggiornamento> createState() => _FoglioAggiornamentoState();
}

class _FoglioAggiornamentoState extends State<_FoglioAggiornamento> {
  double? _avanzamento;
  String? _errore;

  Future<void> _aggiorna() async {
    setState(() {
      _avanzamento = 0;
      _errore = null;
    });
    try {
      await widget.servizio.install(
        widget.aggiornamento,
        onProgress: (f) {
          if (mounted) setState(() => _avanzamento = f);
        },
      );
      // Da qui in poi è l'installer di Android a comandare: il foglio può
      // chiudersi.
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _avanzamento = null;
          _errore = 'Non sono riuscito a scaricare l\'aggiornamento. '
              'Controlla la connessione e riprova.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final a = widget.aggiornamento;
    final inCorso = _avanzamento != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const SavyIconTile(
              icon: Icons.system_update_alt_rounded,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.primary, AppColors.primaryAccent],
              ),
              size: 44,
              radius: 14,
              iconSize: 22,
            ),
            const SizedBox(width: 13),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Aggiornamento disponibile',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                      color: p.ink,
                    ),
                  ),
                  Text(
                    'Savy ${a.version}',
                    style: TextStyle(fontSize: 12.5, color: p.ink3),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        Text(
          a.notes?.trim().isNotEmpty == true
              ? a.notes!.trim()
              : 'Una versione più recente dell\'app è pronta. Scaricala e '
                  'Android la installerà al posto di questa: i tuoi dati '
                  'restano dove sono.',
          style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
        ),
        if (inCorso) ...[
          const SizedBox(height: 18),
          SavyProgressBar(value: _avanzamento!, color: AppColors.primary),
          const SizedBox(height: 6),
          Text(
            _avanzamento! < 1
                ? 'Scaricamento… ${(_avanzamento! * 100).round()}%'
                : 'Apro l\'installer…',
            style: TextStyle(fontSize: 12.5, color: p.ink3),
          ),
        ],
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
        ],
        const SizedBox(height: 20),
        SavyPrimaryButton(
          label: 'Aggiorna ora',
          loading: inCorso,
          onPressed: inCorso ? null : _aggiorna,
        ),
        const SizedBox(height: 6),
        Center(
          child: SavyLink(
            label: 'Più tardi',
            color: p.ink3,
            fontSize: 14,
            onTap: inCorso ? null : () => Navigator.of(context).pop(),
          ),
        ),
      ],
    );
  }
}
