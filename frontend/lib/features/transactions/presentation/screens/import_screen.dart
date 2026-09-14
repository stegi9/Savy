import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/preferences_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/csv_statement.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

/// Import di un estratto conto CSV, in tre passi: file e conto, colonne,
/// esito. La mappatura delle colonne viene ricordata per banca, così la
/// seconda volta il passo di mezzo è già compilato.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  int _passo = 0;
  String? _nomeFile;
  CsvTable? _tabella;
  CsvMapping? _mappatura;
  String? _conto;
  bool _invio = false;
  String? _errore;
  Map<String, dynamic>? _esito;
  List<String> _scarti = const [];

  static String _chiaveMappatura(String firma) => 'csv_mapping:$firma';

  @override
  void initState() {
    super.initState();
    _conto = ref.read(selectedAccountProvider) ??
        ref.read(activeAccountsProvider).firstOrNull?.id;
  }

  Future<void> _scegliFile() async {
    setState(() => _errore = null);
    // Nessun filtro per tipo: Android lo applica sul MIME, e i CSV delle
    // banche arrivano spesso come text/plain o vnd.ms-excel, quindi con
    // il filtro «csv» restavano grigi e non si potevano scegliere.
    final risultato = await FilePicker.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final file = risultato?.files.firstOrNull;
    if (file == null) return;
    final nome = file.name.toLowerCase();
    if (nome.endsWith('.xlsx') ||
        nome.endsWith('.xls') ||
        nome.endsWith('.pdf')) {
      setState(() => _errore = 'Serve un file CSV: quando esporti dalla banca '
          'scegli «CSV» invece di Excel o PDF.');
      return;
    }
    final byte = file.bytes;
    if (byte == null) {
      setState(() => _errore = 'Non sono riuscito a leggere il file.');
      return;
    }

    final tabella = CsvStatement.parse(byte);
    if (tabella.isEmpty) {
      setState(() => _errore = 'Il file è vuoto, o non è un CSV.');
      return;
    }

    // Prima la mappatura ricordata per questa banca, poi un'ipotesi dai
    // nomi delle colonne, altrimenti si parte da zero.
    final salvata = ref
        .read(sharedPreferencesProvider)
        .getString(_chiaveMappatura(tabella.signature));
    CsvMapping? mappatura;
    if (salvata != null) {
      try {
        mappatura = CsvMapping.fromJson(
            (jsonDecode(salvata) as Map).cast<String, dynamic>());
      } catch (_) {
        mappatura = null;
      }
    }
    mappatura ??= CsvStatement.guessMapping(tabella);

    setState(() {
      _nomeFile = file.name;
      _tabella = tabella;
      _mappatura = mappatura ?? const CsvMapping(date: -1, merchant: -1);
      _passo = 1;
    });
  }

  ({List<StatementRow> righe, List<String> scarti})? get _anteprima {
    final t = _tabella;
    final m = _mappatura;
    if (t == null || m == null || !m.isComplete) return null;
    return CsvStatement.apply(t, m);
  }

  Future<void> _importa() async {
    final anteprima = _anteprima;
    final conto = _conto;
    if (anteprima == null || conto == null) return;
    if (anteprima.righe.isEmpty) {
      setState(() => _errore = 'Con queste colonne non esce nessuna riga '
          'leggibile: controlla data e importo.');
      return;
    }

    setState(() {
      _invio = true;
      _errore = null;
    });
    try {
      final esito = await ref.read(apiClientProvider).importTransactions(
            accountId: conto,
            rows: anteprima.righe.map((r) => r.toJson()).toList(),
          );
      await ref.read(sharedPreferencesProvider).setString(
            _chiaveMappatura(_tabella!.signature),
            jsonEncode(_mappatura!.toJson()),
          );
      ref.invalidate(transactionsProvider);
      ref.invalidate(dashboardDataProvider);
      ref.invalidate(spendingReportProvider);
      ref.read(accountsProvider.notifier).refresh();
      if (mounted) {
        setState(() {
          _esito = esito;
          _scarti = anteprima.scarti;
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
              1 => _passoColonne(p),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Esporta i movimenti dalla tua banca in formato CSV e caricali '
          'qui. I movimenti già presenti non vengono duplicati.',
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
          title: 'Scegli il file CSV',
          subtitle: 'Dal telefono, dal cloud o dalla cartella Download',
          onTap: _scegliFile,
        ),
        const SizedBox(height: 22),
        Text(
          'Come esportare',
          style: TextStyle(
              fontSize: 13, fontWeight: FontWeight.w700, color: p.ink2),
        ),
        const SizedBox(height: 6),
        Text(
          'Quasi tutte le banche hanno un pulsante «Esporta» o «Scarica» '
          'nella lista dei movimenti, sull\'app o sul sito. Scegli CSV (o '
          'Excel CSV). Se ti propone un periodo, prendi l\'ultimo mese: '
          'la prossima volta potrai riesportare tutto senza doppioni.',
          style: TextStyle(fontSize: 13, height: 1.5, color: p.ink3),
        ),
      ],
    );
  }

  Widget _passoColonne(SavyPalette p) {
    final t = _tabella!;
    final m = _mappatura!;
    final anteprima = _anteprima;
    final dueColonne = m.amount == null;

    Widget scelta(String etichetta, int? valore, ValueChanged<int?> onScelta,
        {bool opzionale = false}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SavyFieldLabel(etichetta),
            DropdownButtonFormField<int>(
              initialValue: (valore ?? -1) >= 0 ? valore : null,
              isExpanded: true,
              hint: Text(opzionale ? 'Nessuna' : 'Scegli la colonna'),
              items: [
                if (opzionale)
                  const DropdownMenuItem(value: -1, child: Text('Nessuna')),
                for (var i = 0; i < t.headers.length; i++)
                  DropdownMenuItem(
                    value: i,
                    child: Text(
                      '${t.headers[i]}  ·  es. ${t.rows.first[i]}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => onScelta(v == null || v < 0 ? null : v),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '$_nomeFile · ${t.rows.length} righe',
          style: TextStyle(fontSize: 13, color: p.ink3),
        ),
        const SizedBox(height: 14),
        scelta('Data', m.date,
            (v) => setState(() => _mappatura = m.copyWith(date: v ?? -1))),
        scelta('Descrizione / esercente', m.merchant,
            (v) => setState(() => _mappatura = m.copyWith(merchant: v ?? -1))),
        SavySegmented<bool>(
          value: dueColonne,
          segments: const [
            SavySegment(false, 'Importo con segno'),
            SavySegment(true, 'Uscite e entrate separate'),
          ],
          onChanged: (due) => setState(() => _mappatura = due
              ? m.copyWith(amount: null, debit: m.debit ?? -1)
              : m.copyWith(amount: m.amount ?? -1, debit: null, credit: null)),
        ),
        const SizedBox(height: 12),
        if (!dueColonne) ...[
          scelta('Importo', m.amount,
              (v) => setState(() => _mappatura = m.copyWith(amount: v ?? -1))),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Le uscite nel file sono positive',
                  style: TextStyle(fontSize: 13.5, color: p.ink2),
                ),
              ),
              SavyToggle(
                value: m.invertSign,
                onChanged: (v) =>
                    setState(() => _mappatura = m.copyWith(invertSign: v)),
              ),
            ],
          ),
          const SizedBox(height: 12),
        ] else ...[
          scelta('Uscite (dare)', m.debit,
              (v) => setState(() => _mappatura = m.copyWith(debit: v ?? -1))),
          scelta('Entrate (avere)', m.credit,
              (v) => setState(() => _mappatura = m.copyWith(credit: v)),
              opzionale: true),
        ],
        scelta('Note', m.description,
            (v) => setState(() => _mappatura = m.copyWith(description: v)),
            opzionale: true),
        const SizedBox(height: 6),
        if (anteprima != null) ...[
          SavySectionLabel(
            'Anteprima · ${anteprima.righe.length} movimenti'
            '${anteprima.scarti.isEmpty ? '' : ' · ${anteprima.scarti.length} righe scartate'}',
            padding: const EdgeInsets.fromLTRB(0, 8, 0, 10),
          ),
          SavyCard(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                for (var i = 0; i < anteprima.righe.take(5).length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.stroke),
                  _RigaAnteprima(riga: anteprima.righe[i]),
                ],
                if (anteprima.righe.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Nessuna riga leggibile con queste colonne.',
                      style: TextStyle(fontSize: 13.5, color: p.ink3),
                    ),
                  ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 22),
        SavyPrimaryButton(
          label: anteprima == null
              ? 'Scegli le colonne'
              : 'Importa ${anteprima.righe.length} movimenti',
          loading: _invio,
          onPressed:
              anteprima == null || anteprima.righe.isEmpty ? null : _importa,
        ),
        const SizedBox(height: 6),
        Center(
          child: SavyLink(
            label: 'Scegli un altro file',
            color: p.ink3,
            fontSize: 14,
            onTap: () => setState(() {
              _passo = 0;
              _tabella = null;
              _mappatura = null;
              _errore = null;
            }),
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
              if (_scarti.isNotEmpty) ...[
                Divider(height: 1, color: p.stroke),
                riga('Righe illeggibili', _scarti.length, p.negative),
              ],
            ],
          ),
        ),
        if (_scarti.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            _scarti.take(3).join('\n'),
            style: TextStyle(fontSize: 12, color: p.ink3, height: 1.5),
          ),
        ],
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
            onTap: () => setState(() {
              _passo = 0;
              _tabella = null;
              _mappatura = null;
              _esito = null;
              _scarti = const [];
            }),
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
    const nomi = ['File', 'Colonne', 'Esito'];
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

class _RigaAnteprima extends StatelessWidget {
  final StatementRow riga;

  const _RigaAnteprima({required this.riga});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          SizedBox(
            width: 48,
            child: Text(
              '${riga.date.day}/${riga.date.month}',
              style: TextStyle(fontSize: 12.5, color: p.ink3),
            ),
          ),
          Expanded(
            child: Text(
              riga.merchant,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 14, color: p.ink),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            Fmt.euro(riga.amount, signed: true, mask: false),
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: riga.amount > 0 ? p.positive : p.ink,
            ),
          ),
        ],
      ),
    );
  }
}
