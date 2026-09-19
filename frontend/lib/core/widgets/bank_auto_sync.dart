import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../providers/app_providers.dart';
import '../providers/bank_provider.dart';
import 'savy_widgets.dart';

/// Scarica i movimenti dalla banca quando l'app si apre o torna in primo
/// piano, se su questo dispositivo c'è un'applicazione Enable Banking.
///
/// Al massimo ogni sei ore: senza l'utente davanti, le banche concedono
/// in genere quattro letture al giorno per conto, e superarle farebbe
/// fallire anche l'aggiornamento chiesto a mano. L'ultimo tentativo si
/// ricorda fra un avvio e l'altro, perché la PWA riparte da zero a ogni
/// apertura.
class BankAutoSync extends ConsumerStatefulWidget {
  final Widget child;

  const BankAutoSync({super.key, required this.child});

  static const _intervallo = Duration(hours: 6);
  static const _chiave = 'bank_last_auto_sync';
  static bool _inCorso = false;

  @override
  ConsumerState<BankAutoSync> createState() => _BankAutoSyncState();
}

class _BankAutoSyncState extends ConsumerState<BankAutoSync>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _forse());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    if (stato == AppLifecycleState.resumed) _forse();
  }

  Future<void> _forse() async {
    if (BankAutoSync._inCorso) return;
    BankAutoSync._inCorso = true;
    try {
      final banca = await ref.read(bankSettingsProvider.future);
      if (!banca.isUsable) return;

      final prefs = await SharedPreferences.getInstance();
      final ultimo =
          DateTime.tryParse(prefs.getString(BankAutoSync._chiave) ?? '');
      if (ultimo != null &&
          DateTime.now().difference(ultimo) < BankAutoSync._intervallo) {
        return;
      }
      // Segnato prima di provare: un errore non deve far ripetere il
      // tentativo a ogni cambio di app.
      await prefs.setString(
          BankAutoSync._chiave, DateTime.now().toIso8601String());
      if (!mounted) return;

      final esito = await ref.read(apiClientProvider).syncBank();
      if (!mounted) return;
      final nuovi = (esito['imported'] as num?)?.toInt() ?? 0;
      if (nuovi > 0) {
        aggiornaDopoBanca(ref);
        savySnack(
          context,
          nuovi == 1
              ? '1 movimento nuovo dalla banca'
              : '$nuovi movimenti nuovi dalla banca',
          // Possono essere di giorni fa: nella lista per data finirebbero
          // in mezzo agli altri, e passerebbero inosservati.
          actionLabel: 'Vedi',
          onAction: () => context.go(kRottaArrivatiDiRecente),
        );
      }
    } catch (_) {
      // In silenzio: lo stato del collegamento e gli errori si vedono in
      // Impostazioni › Collegamento banca, dove l'utente può riprovare.
    } finally {
      BankAutoSync._inCorso = false;
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
