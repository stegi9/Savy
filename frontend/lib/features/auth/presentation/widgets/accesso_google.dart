import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/widgets/savy_widgets.dart';

/// Il logo di Google, disegnato invece che caricato da un file: sono
/// quattro tracciati, e un asset in più vorrebbe dire una voce in più nel
/// pubspec e un file da ricordarsi di spedire con ogni build.
const _logoGoogle = '''
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 18 18">
<path fill="#4285F4" d="M17.64 9.2045c0-.6381-.0573-1.2518-.1636-1.8409H9v3.4814h4.8436c-.2086 1.125-.8427 2.0782-1.7959 2.7164v2.2581h2.9087c1.7018-1.5668 2.6836-3.874 2.6836-6.615z"/>
<path fill="#34A853" d="M9 18c2.43 0 4.4673-.806 5.9564-2.1805l-2.9087-2.2581c-.8059.54-1.8368.8591-3.0477.8591-2.344 0-4.3282-1.5831-5.036-3.7104H.9574v2.3318C2.4382 15.9832 5.4818 18 9 18z"/>
<path fill="#FBBC05" d="M3.964 10.71c-.18-.54-.2822-1.1168-.2822-1.71s.1023-1.17.2823-1.71V4.9582H.9573A8.9965 8.9965 0 0 0 0 9c0 1.4523.3477 2.8268.9573 4.0418L3.964 10.71z"/>
<path fill="#EA4335" d="M9 3.5795c1.3214 0 2.5077.4541 3.4405 1.346l2.5813-2.5814C13.4632.8918 11.426 0 9 0 5.4818 0 2.4382 2.0168.9573 4.9582L3.964 7.29C4.6718 5.1627 6.6559 3.5795 9 3.5795z"/>
</svg>
''';

/// Quello che l'app tiene in mano mentre l'utente è su Google.
///
/// Il `pollToken` è il segreto con cui si ritira la sessione: resta in
/// memoria e non finisce né nelle preferenze né su disco. Se il sistema
/// chiude l'app mentre l'utente è nel browser, l'accesso va semplicemente
/// ricominciato — che costa un tocco, a differenza del consenso a una
/// banca, e non lascia in giro una chiave di sessione.
class AttesaGoogle {
  final String state;
  final String pollToken;
  final String url;

  const AttesaGoogle({
    required this.state,
    required this.pollToken,
    required this.url,
  });
}

/// «Continua con Google», con sotto il giro che porta all'accesso.
///
/// Compare solo se il server sa farlo: dipende da due variabili
/// d'ambiente del backend, e un pulsante che non può funzionare è peggio
/// di un pulsante che non c'è.
class PulsanteGoogle extends ConsumerStatefulWidget {
  /// Chiamata con i token quando Google ha confermato chi è l'utente.
  final Future<void> Function(Map<String, dynamic> sessione) onAccesso;

  /// Vero mentre è in corso l'accesso con email e password: i due modi di
  /// entrare non devono poter partire insieme.
  final bool disabilitato;

  const PulsanteGoogle({
    super.key,
    required this.onAccesso,
    this.disabilitato = false,
  });

  @override
  ConsumerState<PulsanteGoogle> createState() => _PulsanteGoogleState();
}

class _PulsanteGoogleState extends ConsumerState<PulsanteGoogle> {
  bool _avvio = false;

  Future<void> _entra() async {
    setState(() => _avvio = true);
    try {
      final avvio = await ref.read(apiClientProvider).startGoogleLogin();
      if (!mounted) return;
      final attesa = AttesaGoogle(
        state: avvio['state'] as String,
        pollToken: avvio['poll_token'] as String,
        url: avvio['url'] as String,
      );
      final sessione = await showSavySheet<Map<String, dynamic>>(
        context,
        builder: (_) => _FoglioGoogle(attesa: attesa),
      );
      if (sessione != null) await widget.onAccesso(sessione);
    } catch (e) {
      if (mounted) {
        savySnack(
          context,
          savyErrorMessage(e, 'Non riesco ad avviare l\'accesso con Google.'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _avvio = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final disponibile =
        ref.watch(googleLoginEnabledProvider).valueOrNull ?? false;
    if (!disponibile) return const SizedBox.shrink();

    final p = context.savy;
    final attivo = !_avvio && !widget.disabilitato;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(child: Divider(color: p.stroke, height: 1)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text(
                'oppure',
                style: TextStyle(fontSize: 12.5, color: p.ink3),
              ),
            ),
            Expanded(child: Divider(color: p.stroke, height: 1)),
          ],
        ),
        const SizedBox(height: 16),
        Material(
          color: p.surface,
          borderRadius: BorderRadius.circular(18),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: attivo ? _entra : null,
            child: Container(
              padding: const EdgeInsets.symmetric(vertical: 16),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.stroke),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_avvio)
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2.2),
                    )
                  else
                    SvgPicture.string(_logoGoogle, width: 18, height: 18),
                  const SizedBox(width: 12),
                  Text(
                    'Continua con Google',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: attivo ? p.ink : p.ink3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Aspetta che Google rimandi indietro l'utente, poi ritira la sessione.
///
/// La pagina di Google si apre da un pulsante di questo foglio e non
/// subito dopo la richiesta al server: Safari blocca le finestre che non
/// nascono da un tocco, e sulla PWA l'accesso non partirebbe.
class _FoglioGoogle extends ConsumerStatefulWidget {
  final AttesaGoogle attesa;

  const _FoglioGoogle({required this.attesa});

  @override
  ConsumerState<_FoglioGoogle> createState() => _FoglioGoogleState();
}

class _FoglioGoogleState extends ConsumerState<_FoglioGoogle>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _controllo = false;
  bool _aperta = false;
  String? _errore;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _controlla());
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    // Tornati nell'app dal browser: è il momento in cui l'accesso è quasi
    // sempre già concluso, e aspettare il prossimo giro del timer
    // sembrerebbe lentezza.
    if (stato == AppLifecycleState.resumed) _controlla();
  }

  Future<void> _apri() async {
    setState(() => _aperta = true);
    await launchUrl(
      Uri.parse(widget.attesa.url),
      mode: LaunchMode.externalApplication,
    );
  }

  Future<void> _controlla() async {
    if (_controllo || _errore != null) return;
    _controllo = true;
    try {
      final stato = await ref.read(apiClientProvider).googleSession(
            state: widget.attesa.state,
            pollToken: widget.attesa.pollToken,
          );
      if (!mounted) return;
      switch (stato['status']) {
        case 'ready':
          _timer?.cancel();
          Navigator.pop(context, stato);
        case 'error':
          _timer?.cancel();
          setState(() =>
              _errore = stato['message'] as String? ?? 'Accesso non riuscito.');
      }
    } catch (e) {
      // Un errore di rete durante l'attesa non chiude il foglio: si
      // riprova al giro successivo. Un 4xx invece è definitivo.
      final definitivo = savyErrorMessage(e, '') != '';
      if (definitivo && mounted) {
        _timer?.cancel();
        setState(() => _errore = savyErrorMessage(e));
      }
    } finally {
      _controllo = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            SvgPicture.string(_logoGoogle, width: 22, height: 22),
            const SizedBox(width: 10),
            Text(
              'Accedi con Google',
              style: TextStyle(
                  fontSize: 20, fontWeight: FontWeight.w700, color: p.ink),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (_errore != null) ...[
          _Avviso(testo: _errore!, colore: p.negative),
          const SizedBox(height: 18),
          SavyPrimaryButton(
            label: 'Chiudi',
            onPressed: () => Navigator.pop(context),
          ),
        ] else ...[
          Text(
            'Si apre la pagina di Google, dove scegli con quale account '
            'entrare. Savy riceve solo il tuo nome e il tuo indirizzo '
            'email: nient\'altro del tuo account Google.',
            style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
          ),
          const SizedBox(height: 18),
          SavyPrimaryButton(
            label: _aperta ? 'Riapri la pagina di Google' : 'Apri Google',
            onPressed: widget.attesa.url.isEmpty ? null : _apri,
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: 10),
              Text(
                _aperta ? 'In attesa di Google…' : 'Pronto quando vuoi',
                style: TextStyle(fontSize: 13.5, color: p.ink3),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Center(
            child: SavyLink(
              label: 'Annulla',
              color: p.ink3,
              fontSize: 14,
              onTap: () => Navigator.pop(context),
            ),
          ),
        ],
      ],
    );
  }
}

class _Avviso extends StatelessWidget {
  final String testo;
  final Color colore;

  const _Avviso({required this.testo, required this.colore});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colore.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colore.withValues(alpha: 0.25)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline_rounded, size: 18, color: colore),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              testo,
              style: TextStyle(fontSize: 13, height: 1.45, color: p.ink2),
            ),
          ),
        ],
      ),
    );
  }
}
