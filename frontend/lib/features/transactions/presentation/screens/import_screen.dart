import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/ai_provider.dart';
import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

/// Import di un estratto conto: CSV, Excel o PDF.
///
/// Il file lo legge il server, che riconosce le colonne dalle intestazioni
/// e, dove non bastano — o quando è un PDF — lo fa leggere al modello
/// dell'utente. Qui si sceglie il file, si guarda l'anteprima e si
/// conferma: nessuna colonna da indicare a mano.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  int _passo = 0;
  String? _nomeFile;
  String? _conto;
  bool _analisi = false;
  bool _invio = false;
  String? _errore;

  /// Movimenti proposti dal server, con la categoria già scelta dove è
  /// stato possibile. L'utente può correggerla prima di importare.
  List<Map<String, dynamic>> _righe = [];
  Map<String, dynamic> _analisiInfo = const {};
  Map<String, dynamic>? _esito;

  @override
  void initState() {
    super.initState();
    _conto = ref.read(selectedAccountProvider) ??
        ref.read(activeAccountsProvider).firstOrNull?.id;
  }

  Future<void> _scegliFile() async {
    setState(() => _errore = null);
    // Nessun filtro per tipo: Android lo applica sul MIME, e i file delle
    // banche arrivano con le etichette più varie.
    final risultato = await FilePicker.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final file = risultato?.files.firstOrNull;
    if (file == null) return;

    final byte = file.bytes;
    if (byte == null) {
      setState(() => _errore = 'Non sono riuscito a leggere il file.');
      return;
    }

    setState(() {
      _nomeFile = file.name;
      _analisi = true;
      _errore = null;
      _passo = 1;
    });

    try {
      final analisi = await ref.read(apiClientProvider).analyzeStatement(
            filename: file.name,
            bytes: byte,
          );
      if (!mounted) return;
      setState(() {
        _righe = ((analisi['rows'] as List?) ?? const [])
            .whereType<Map>()
            .map((r) => r.cast<String, dynamic>())
            .toList();
        _analisiInfo = analisi;
        _analisi = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _analisi = false;
        _passo = 0;
        _errore = savyErrorMessage(
          e,
          'Non sono riuscito a leggere il file. Riprova, oppure esporta '
          'dalla banca un altro formato.',
        );
      });
    }
  }

  Future<void> _cambiaCategoria(int indice) async {
    final riga = _righe[indice];
    final entrata = (riga['amount'] as num) > 0;
    final categorie = (ref.read(categoriesProvider).valueOrNull ?? const [])
        .whereType<Map>()
        .map((c) => c.cast<String, dynamic>())
        .where((c) =>
            (c['category_type'] ?? 'expense') ==
            (entrata ? 'income' : 'expense'))
        .toList(growable: false);

    final scelta = await showSavySheet<Map<String, dynamic>>(
      context,
      builder: (sheetContext) => _SceltaCategoria(
        categorie: categorie,
        attuale: riga['category_id'] as String?,
      ),
    );
    if (scelta == null || !mounted) return;

    setState(() {
      riga['category_id'] = scelta['id'];
      riga['category_name'] = scelta['name'];
      riga['category_color'] = scelta['color'];
      riga['category_icon'] = scelta['icon'];
    });
  }

  Future<void> _importa() async {
    final conto = _conto;
    if (conto == null || _righe.isEmpty) return;

    setState(() {
      _invio = true;
      _errore = null;
    });
    try {
      final esito = await ref.read(apiClientProvider).importTransactions(
            accountId: conto,
            rows: _righe
                .map((r) => {
                      'date': r['date'],
                      'amount': r['amount'],
                      'merchant': r['merchant'],
                      if (r['description'] != null)
                        'description': r['description'],
                      if (r['category_id'] != null)
                        'category_id': r['category_id'],
                    })
                .toList(),
          );
      ref.invalidate(transactionsProvider);
      ref.invalidate(dashboardDataProvider);
      ref.invalidate(spendingReportProvider);
      ref.read(accountsProvider.notifier).refresh();
      if (mounted) {
        setState(() {
          _esito = esito;
          _passo = 2;
          _invio = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _invio = false;
          _errore = savyErrorMessage(
              e, 'Non sono riuscito a importare i movimenti. Riprova.');
        });
      }
    }
  }

  void _ricomincia() {
    setState(() {
      _passo = 0;
      _righe = [];
      _analisiInfo = const {};
      _esito = null;
      _errore = null;
      _nomeFile = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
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
            const SavyTopBar(
              title: 'Importa estratto conto',
              fallbackRoute: '/transactions',
            ),
            _Passi(corrente: _passo),
            const SizedBox(height: 18),
            switch (_passo) {
              0 => _passoFile(p),
              1 => _passoAnteprima(p),
              _ => _passoEsito(p),
            },
            if (_errore != null) ...[
              const SizedBox(height: 14),
              Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _passoFile(SavyPalette p) {
    final conti = ref.watch(activeAccountsProvider);
    final aiConfigurata = ref.watch(aiConfiguredProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Esporta i movimenti dalla tua banca e caricali qui: CSV, Excel '
          'o PDF. Ci penso io a capire come è fatto il file e a proporre '
          'le categorie; i movimenti già presenti non vengono duplicati.',
          style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
        ),
        const SizedBox(height: 18),
        if (conti.length > 1) ...[
          const SavyFieldLabel('Su quale conto'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final c in conti)
                SavyChoiceChip(
                  label: c.name,
                  swatch: c.displayColor,
                  selected: _conto == c.id,
                  onTap: () => setState(() => _conto = c.id),
                ),
            ],
          ),
          const SizedBox(height: 18),
        ],
        SavyDashedButton(
          title: 'Scegli il file',
          subtitle: 'CSV, Excel o PDF',
          onTap: _scegliFile,
        ),
        const SizedBox(height: 22),
        _Nota(
          icona: aiConfigurata
              ? Icons.auto_awesome_rounded
              : Icons.lightbulb_outline_rounded,
          colore: aiConfigurata ? AppColors.primaryAccent : p.ink3,
          testo: aiConfigurata
              ? 'Il tuo modello AI leggerà i file meno ordinati e i PDF, e '
                  'proporrà una categoria per ogni movimento.'
              : 'I file con intestazioni chiare li leggo da solo. Per i PDF '
                  'e per i tracciati insoliti serve una chiave AI: la '
                  'aggiungi in Impostazioni › Intelligenza artificiale.',
        ),
        const SizedBox(height: 14),
        Text(
          'Come esportare',
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w700, color: p.ink2),
        ),
        const SizedBox(height: 6),
        Text(
          'Quasi tutte le banche hanno «Esporta» o «Scarica» nella lista dei '
          'movimenti, sull\'app o sul sito. Se puoi scegliere, preferisci '
          'CSV o Excel: sono più precisi del PDF. Se ti propone un periodo, '
          'prendi l\'ultimo mese: la prossima volta potrai riesportare tutto '
          'senza doppioni.',
          style: TextStyle(fontSize: 13, height: 1.5, color: p.ink3),
        ),
      ],
    );
  }

  Widget _passoAnteprima(SavyPalette p) {
    if (_analisi) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 40),
        child: Column(
          children: [
            const CircularProgressIndicator(strokeWidth: 2.5),
            const SizedBox(height: 18),
            Text(
              'Sto leggendo ${_nomeFile ?? 'il file'}…',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: p.ink,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Riconosco i movimenti e propongo le categorie. Per un PDF '
              'può volerci qualche decina di secondi.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, height: 1.45, color: p.ink3),
            ),
          ],
        ),
      );
    }

    final categorizzati = _righe.where((r) => r['category_id'] != null).length;
    final motiviScarti =
        ((_analisiInfo['skipped'] as List?) ?? const []).cast<String>();
    final scarti = motiviScarti.length;
    final conAi = _analisiInfo['ai_used'] == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$_nomeFile · ${_righe.length} movimenti'
          '${scarti > 0 ? ' · $scarti righe saltate' : ''}',
          style: TextStyle(fontSize: 13, color: p.ink3),
        ),
        const SizedBox(height: 12),
        // Una riga che sparisce senza dire perché è peggio di un errore:
        // qui si dice quante righe sono e cosa non si è capito.
        if (scarti > 0) ...[
          _Nota(
            icona: Icons.warning_amber_rounded,
            colore: p.warn,
            testo: scarti == 1
                ? 'Una riga non sono riuscito a leggerla: '
                    '${motiviScarti.first}. Le altre ci sono tutte.'
                : '$scarti righe non sono riuscito a leggerle: '
                    '${motiviScarti.take(3).join(" · ")}'
                    '${scarti > 3 ? ' e altre ${scarti - 3}' : ''}. '
                    'Puoi aggiungerle a mano dopo.',
          ),
          const SizedBox(height: 10),
        ],
        _Nota(
          icona: conAi
              ? Icons.auto_awesome_rounded
              : Icons.check_circle_outline_rounded,
          colore: conAi ? AppColors.primaryAccent : p.positive,
          testo: conAi
              ? 'Letto dal tuo modello AI. $categorizzati movimenti su '
                  '${_righe.length} hanno già una categoria: tocca una riga '
                  'per cambiarla.'
              : 'Riconosciuto dalle intestazioni. $categorizzati movimenti '
                  'su ${_righe.length} hanno già una categoria: tocca una '
                  'riga per cambiarla.',
        ),
        const SizedBox(height: 16),
        SavyCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              for (var i = 0; i < _righe.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.stroke),
                _RigaAnteprima(
                  riga: _righe[i],
                  onTap: () => _cambiaCategoria(i),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        SavyPrimaryButton(
          label: 'Importa ${_righe.length} movimenti',
          loading: _invio,
          onPressed: _righe.isEmpty ? null : _importa,
        ),
        const SizedBox(height: 6),
        Center(
          child: SavyLink(
            label: 'Scegli un altro file',
            color: p.ink3,
            fontSize: 14,
            onTap: _ricomincia,
          ),
        ),
      ],
    );
  }

  Widget _passoEsito(SavyPalette p) {
    final e = _esito ?? const {};
    final importati = (e['imported'] as num?)?.toInt() ?? 0;
    final doppi = (e['skipped_duplicates'] as num?)?.toInt() ?? 0;
    final daRivedere = (e['needs_review'] as num?)?.toInt() ?? 0;

    Widget riga(String etichetta, int n, Color colore) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(etichetta,
                    style: TextStyle(fontSize: 14.5, color: p.ink)),
              ),
              Text(
                '$n',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: colore,
                ),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SavyEmptyState(
          icon: Icons.check_rounded,
          title: importati == 0 ? 'Niente di nuovo' : 'Fatto',
          message: importati == 0
              ? 'Tutti i movimenti del file erano già registrati.'
              : 'I movimenti sono nel conto. Quelli da categorizzare li '
                  'trovi in Movimenti con il filtro apposito.',
        ),
        SavyCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              riga('Importati', importati, p.positive),
              Divider(height: 1, color: p.stroke),
              riga('Già presenti, saltati', doppi, p.ink3),
              Divider(height: 1, color: p.stroke),
              riga('Da categorizzare', daRivedere, p.warn),
            ],
          ),
        ),
        const SizedBox(height: 22),
        SavyPrimaryButton(
          label: 'Vai ai movimenti',
          onPressed: () => context.go('/transactions'),
        ),
        const SizedBox(height: 6),
        Center(
          child: SavyLink(
            label: 'Importa un altro file',
            color: p.ink3,
            fontSize: 14,
            onTap: _ricomincia,
          ),
        ),
      ],
    );
  }
}

class _Passi extends StatelessWidget {
  final int corrente;

  const _Passi({required this.corrente});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    const nomi = ['File', 'Anteprima', 'Esito'];
    return Row(
      children: [
        for (var i = 0; i < nomi.length; i++) ...[
          if (i > 0)
            Expanded(
              child: Container(
                height: 2,
                margin: const EdgeInsets.symmetric(horizontal: 8),
                color: i <= corrente ? AppColors.primary : p.stroke,
              ),
            ),
          Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i <= corrente ? AppColors.primary : p.chip,
                ),
                child: Text(
                  '${i + 1}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: i <= corrente ? Colors.white : p.ink3,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Text(
                nomi[i],
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: i == corrente ? p.ink : p.ink3,
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Riquadro con un'avvertenza breve.
class _Nota extends StatelessWidget {
  final IconData icona;
  final Color colore;
  final String testo;

  const _Nota({
    required this.icona,
    required this.colore,
    required this.testo,
  });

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
          Icon(icona, size: 18, color: colore),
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

class _RigaAnteprima extends StatelessWidget {
  final Map<String, dynamic> riga;
  final VoidCallback onTap;

  const _RigaAnteprima({required this.riga, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final importo = (riga['amount'] as num).toDouble();
    final data = DateTime.tryParse(riga['date']?.toString() ?? '');
    final categoria = riga['category_name']?.toString();
    final colore =
        Fmt.hexColor(riga['category_color'] as String?, fallback: p.ink3);

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        child: Row(
          children: [
            SavyIconTile(
              icon: categoria == null
                  ? Icons.help_outline_rounded
                  : CategoryIcons.of(riga['category_icon'] as String?),
              color: categoria == null ? p.chip : colore,
              foreground: categoria == null ? p.ink3 : Colors.white,
              size: 36,
              radius: 12,
              iconSize: 18,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    riga['merchant']?.toString() ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 14, color: p.ink),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${data == null ? '' : '${data.day}/${data.month} · '}'
                    '${categoria ?? 'Da categorizzare'}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight:
                          categoria == null ? FontWeight.w600 : FontWeight.w400,
                      color: categoria == null ? p.warn : p.ink3,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              Fmt.euro(importo, signed: true, mask: false),
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w600,
                color: importo > 0 ? p.positive : p.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SceltaCategoria extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;
  final String? attuale;

  const _SceltaCategoria({required this.categorie, required this.attuale});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SavySheetHeader(title: 'Categoria'),
        if (categorie.isEmpty)
          Text(
            'Non hai categorie di questo tipo.',
            style: TextStyle(fontSize: 14.5, color: p.ink2),
          )
        else
          for (final c in categorie)
            InkWell(
              onTap: () => Navigator.pop(context, c),
              borderRadius: BorderRadius.circular(14),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Row(
                  children: [
                    SavyIconTile(
                      icon: CategoryIcons.of(c['icon'] as String?),
                      color: Fmt.hexColor(c['color'] as String?,
                          fallback: AppColors.primary),
                      size: 38,
                      radius: 12,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        c['name']?.toString() ?? '',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: p.ink,
                        ),
                      ),
                    ),
                    if (c['id'] == attuale)
                      const Icon(Icons.check_rounded, color: AppColors.primary),
                  ],
                ),
              ),
            ),
      ],
    );
  }
}
