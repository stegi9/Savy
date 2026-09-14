import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/auth_provider.dart';
import '../../../../core/providers/bank_provider.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

/// «I tuoi dati»: portarli via, o cancellare tutto.
///
/// Serve perché l'app viene data ad altre persone: i loro dati devono poter
/// uscire e sparire senza passare da chi la gestisce.
class MyDataSheet extends ConsumerStatefulWidget {
  const MyDataSheet({super.key});

  @override
  ConsumerState<MyDataSheet> createState() => _MyDataSheetState();
}

/// Quanti movimenti provengono da un import di estratto conto.
final importedCountProvider = FutureProvider.autoDispose<int>((ref) async {
  return ref.read(apiClientProvider).countImportedTransactions();
});

class _MyDataSheetState extends ConsumerState<MyDataSheet> {
  bool _esportazione = false;

  Future<void> _esporta() async {
    setState(() => _esportazione = true);
    try {
      final byte = await ref.read(apiClientProvider).exportMyData();
      final nome =
          'savy-${DateTime.now().toIso8601String().substring(0, 10)}.json';
      if (kIsWeb) {
        // Sul web non c'è un file system dove appoggiare il file: si
        // condivide direttamente il contenuto.
        await SharePlus.instance.share(ShareParams(
          files: [
            XFile.fromData(Uint8List.fromList(byte),
                name: nome, mimeType: 'application/json')
          ],
        ));
      } else {
        final cartella = await getTemporaryDirectory();
        final file = File('${cartella.path}/$nome');
        await file.writeAsBytes(byte);
        await SharePlus.instance.share(ShareParams(
          files: [XFile(file.path, mimeType: 'application/json')],
          subject: 'I miei dati Savy',
        ));
      }
    } catch (e) {
      if (mounted) {
        savySnack(context,
            savyErrorMessage(e, 'Non sono riuscito a preparare il file.'),
            error: true);
      }
    } finally {
      if (mounted) setState(() => _esportazione = false);
    }
  }

  Future<void> _eliminaImportati(int quanti) async {
    final conferma = await savyConfirm(
      context,
      title: 'Eliminare i movimenti importati?',
      message: 'Spariscono i $quanti movimenti arrivati da un estratto '
          'conto o dalla banca. Quelli che hai scritto a mano restano. '
          'Potrai reimportare i file quando vuoi, e dalla banca, alla '
          'prossima sincronizzazione, tornano gli ultimi 90 giorni.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!conferma) return;

    try {
      final eliminati =
          await ref.read(apiClientProvider).deleteImportedTransactions();
      ref.invalidate(importedCountProvider);
      ref.invalidate(bankConnectionsProvider);
      ref.invalidate(transactionsProvider);
      ref.invalidate(dashboardDataProvider);
      ref.invalidate(spendingReportProvider);
      ref.read(accountsProvider.notifier).refresh();
      if (mounted) {
        savySnack(
          context,
          eliminati == 1
              ? '1 movimento eliminato'
              : '$eliminati movimenti eliminati',
        );
      }
    } catch (e) {
      if (mounted) savySnack(context, savyErrorMessage(e), error: true);
    }
  }

  Future<void> _elimina() async {
    final parola = await showSavySheet<String>(
      context,
      builder: (_) => const _ConfermaEliminazione(),
    );
    if (parola != 'ELIMINA' || !mounted) return;

    try {
      await ref.read(apiClientProvider).deleteMyAccount();
    } catch (e) {
      if (mounted) savySnack(context, savyErrorMessage(e), error: true);
      return;
    }

    await ref.read(authStateProvider.notifier).logout();
    ref.invalidate(dashboardDataProvider);
    ref.invalidate(transactionsProvider);
    ref.invalidate(categoriesProvider);
    ref.invalidate(billsProvider);
    ref.invalidate(userSettingsProvider);
    ref.invalidate(spendingReportProvider);
    ref.invalidate(accountsProvider);
    ref.read(selectedAccountProvider.notifier).state = null;

    if (!mounted) return;
    Navigator.of(context).pop();
    context.go('/login');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'I tuoi dati'),
        Text(
          'Conti, movimenti, categorie e bollette sono tuoi: puoi portarli '
          'via in un file, o cancellare tutto.',
          style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
        ),
        const SizedBox(height: 10),
        SavySheetAction(
          icon: Icons.ios_share_rounded,
          label: _esportazione ? 'Preparo il file…' : 'Esporta tutto (JSON)',
          onTap: _esportazione ? () {} : _esporta,
        ),
        // Compare solo se c'è qualcosa da annullare.
        ...ref.watch(importedCountProvider).maybeWhen(
              data: (quanti) => quanti == 0
                  ? const <Widget>[]
                  : <Widget>[
                      SavySheetAction(
                        icon: Icons.undo_rounded,
                        label: 'Elimina i $quanti movimenti importati',
                        onTap: () => _eliminaImportati(quanti),
                      ),
                    ],
              orElse: () => const <Widget>[],
            ),
        SavySheetAction(
          icon: Icons.delete_forever_outlined,
          label: 'Elimina l\'account',
          color: p.negative,
          onTap: _elimina,
        ),
      ],
    );
  }
}

class _ConfermaEliminazione extends StatefulWidget {
  const _ConfermaEliminazione();

  @override
  State<_ConfermaEliminazione> createState() => _ConfermaEliminazioneState();
}

class _ConfermaEliminazioneState extends State<_ConfermaEliminazione> {
  final _testo = TextEditingController();

  @override
  void dispose() {
    _testo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final pronto = _testo.text.trim().toUpperCase() == 'ELIMINA';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Eliminare l\'account?'),
        Text(
          'Vengono cancellati per sempre profilo, conti, movimenti, '
          'categorie e bollette. Non si può annullare. Se vuoi tenerne una '
          'copia, esporta prima i dati.',
          style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
        ),
        const SizedBox(height: 16),
        const SavyFieldLabel('Scrivi ELIMINA per confermare'),
        TextField(
          controller: _testo,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'ELIMINA'),
        ),
        const SizedBox(height: 20),
        SavyPrimaryButton(
          label: 'Elimina tutto',
          color: p.negative,
          onPressed: pronto ? () => Navigator.pop(context, 'ELIMINA') : null,
        ),
      ],
    );
  }
}
