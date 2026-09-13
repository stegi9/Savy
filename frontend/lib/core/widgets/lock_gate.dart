import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/app_lock_provider.dart';
import '../providers/auth_provider.dart';
import '../services/app_lock_service.dart';
import '../services/biometric_auth_service.dart';
import '../theme/app_colors.dart';
import '../theme/savy_palette.dart';
import 'savy_widgets.dart';

/// Copre l'app con la schermata di sblocco quando serve.
///
/// Sta sopra il router, così vale per qualunque pagina. L'app sotto resta
/// montata ma nascosta: allo sblocco si ritrova esattamente dov'era.
class LockGate extends ConsumerStatefulWidget {
  final Widget child;

  const LockGate({super.key, required this.child});

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    final notifier = ref.read(appLockProvider.notifier);
    switch (stato) {
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        notifier.onPaused();
      case AppLifecycleState.resumed:
        notifier.onResumed();
      default:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    // Senza sessione non c'è niente da proteggere: la pagina di accesso
    // deve restare raggiungibile anche a chi ha dimenticato il PIN.
    final autenticato = ref.watch(authStateProvider).isAuthenticated;
    final coperto =
        autenticato && lock.enabled && (lock.locked || lock.loading);

    return Stack(
      fit: StackFit.expand,
      children: [
        // Nascosta e non toccabile, ma viva.
        ExcludeSemantics(
          excluding: coperto,
          child: Offstage(offstage: coperto, child: widget.child),
        ),
        if (coperto) const LockScreen(),
      ],
    );
  }
}

/// Schermata di sblocco: PIN a quattro cifre, con impronta o volto se
/// abilitati.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String _pin = '';
  bool _errore = false;
  bool _verifica = false;
  bool _biometriaTentata = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _provaBiometria());
  }

  Future<void> _provaBiometria() async {
    if (_biometriaTentata || !ref.read(appLockProvider).biometric) return;
    _biometriaTentata = true;
    final ok = await BiometricAuthService()
        .authenticate(reason: 'Sblocca Savy', useErrorDialogs: false);
    if (ok && mounted) ref.read(appLockProvider.notifier).unlock();
  }

  Future<void> _tasto(String t) async {
    if (_verifica) return;
    HapticFeedback.selectionClick();
    setState(() {
      _errore = false;
      if (t == '⌫') {
        if (_pin.isNotEmpty) _pin = _pin.substring(0, _pin.length - 1);
      } else if (_pin.length < AppLockService.pinLength) {
        _pin += t;
      }
    });
    if (_pin.length == AppLockService.pinLength) await _controlla();
  }

  Future<void> _controlla() async {
    setState(() => _verifica = true);
    final ok = await ref.read(appLockProvider.notifier).unlockWithPin(_pin);
    if (!mounted) return;
    if (!ok) {
      HapticFeedback.heavyImpact();
      setState(() {
        _errore = true;
        _pin = '';
        _verifica = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final biometria = ref.watch(appLockProvider).biometric;

    return Material(
      color: p.background,
      child: SavyBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const SavyIconTile(
                      text: 'S',
                      size: 58,
                      radius: 20,
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [AppColors.primary, AppColors.primaryDark],
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Inserisci il PIN',
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _errore ? 'PIN sbagliato, riprova.' : 'Per aprire Savy',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: _errore ? p.negative : p.ink2,
                      ),
                    ),
                    const SizedBox(height: 26),
                    PinDots(
                      filled: _pin.length,
                      error: _errore,
                    ),
                    const SizedBox(height: 30),
                    PinKeypad(
                      onKey: _tasto,
                      extra: biometria
                          ? IconButton(
                              tooltip: 'Usa impronta o volto',
                              onPressed: () {
                                _biometriaTentata = false;
                                _provaBiometria();
                              },
                              icon: const Icon(Icons.fingerprint_rounded,
                                  size: 28, color: AppColors.primary),
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// I pallini del PIN: pieni man mano che si digita.
class PinDots extends StatelessWidget {
  final int filled;
  final bool error;

  const PinDots({super.key, required this.filled, this.error = false});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        for (var i = 0; i < AppLockService.pinLength; i++)
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 14,
            height: 14,
            margin: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: error
                  ? p.negative
                  : i < filled
                      ? AppColors.primary
                      : Colors.transparent,
              border: Border.all(
                color: error ? p.negative : AppColors.primary,
                width: 1.5,
              ),
            ),
          ),
      ],
    );
  }
}

/// Tastierino numerico, con un tasto extra opzionale in basso a sinistra.
class PinKeypad extends StatelessWidget {
  final ValueChanged<String> onKey;
  final Widget? extra;

  const PinKeypad({super.key, required this.onKey, this.extra});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    Widget tasto(String t) => Material(
          color: p.surface,
          shape: CircleBorder(side: BorderSide(color: p.stroke)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => onKey(t),
            child: SizedBox(
              width: 72,
              height: 72,
              child: Center(
                child: t == '⌫'
                    ? Icon(Icons.backspace_outlined,
                        size: 22, color: p.ink, semanticLabel: 'Cancella')
                    : Text(
                        t,
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
              ),
            ),
          ),
        );

    return Column(
      children: [
        for (final riga in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [for (final t in riga) tasto(t)],
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            SizedBox(width: 72, height: 72, child: Center(child: extra)),
            tasto('0'),
            SizedBox(
              width: 72,
              height: 72,
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => onKey('⌫'),
                  child: Icon(Icons.backspace_outlined,
                      size: 22, color: p.ink, semanticLabel: 'Cancella'),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
