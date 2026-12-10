import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/utils/periodi.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';
import '../../data/models/transaction_model.dart';

/// Esito del foglio, quando si chiude per un motivo.
const _salvato = 'salvato';
const _eliminato = 'eliminato';

/// Esito di un salvataggio che ha messo nella stessa categoria anche
/// altri movimenti dello stesso esercente: «salvato:3».
String _salvatoConAltri(int altri) => altri > 0 ? '$_salvato:$altri' : _salvato;

/// La conferma di un salvataggio. Se la categoria è passata anche ad altri
/// movimenti lo dice: senza, quei movimenti cambiavano categoria in
/// silenzio e sembravano spariti dalla lista.
String? _messaggioSalvato(String? esito, String base) {
  if (esito == null || !esito.startsWith(_salvato)) return null;
  final altri = int.tryParse(esito.split(':').last) ?? 0;
  if (altri == 0) return base;
  return altri == 1
      ? '$base. Stessa categoria anche per un altro movimento dello stesso '
          'esercente'
      : '$base. Stessa categoria anche per altri $altri movimenti dello '
          'stesso esercente';
}

/// Quanti altri movimenti il server ha messo nella stessa categoria.
int _altriAggiornati(Map<String, dynamic>? dati) =>
    (dati?['similar_updated'] as num?)?.toInt() ?? 0;

/// Apre il foglio del nuovo movimento e, se viene salvato, lo conferma.
Future<void> openNewTransaction(BuildContext context) async {
  final esito = await showSavySheet<String>(
    context,
    builder: (_) => const NewTransactionSheet(),
  );
  final messaggio = _messaggioSalvato(esito, 'Movimento salvato');
  if (messaggio != null && context.mounted) savySnack(context, messaggio);
}

/// Apre un movimento esistente per modificarlo o eliminarlo.
Future<void> openEditTransaction(
    BuildContext context, TransactionModel movimento) async {
  final esito = await showSavySheet<String>(
    context,
    builder: (_) => NewTransactionSheet(movimento: movimento),
  );
  if (!context.mounted) return;
  final messaggio = _messaggioSalvato(esito, 'Movimento aggiornato');
  if (messaggio != null) savySnack(context, messaggio);
  if (esito == _eliminato) savySnack(context, 'Movimento eliminato');
}

/// Le cifre da mettere nel tastierino per un importo: 62.4 → «62,4».
String cifrePerImporto(double importo) {
  var testo = importo.abs().toStringAsFixed(2);
  if (testo.endsWith('.00')) {
    testo = testo.substring(0, testo.length - 3);
  } else if (testo.endsWith('0')) {
    testo = testo.substring(0, testo.length - 1);
  }
  return testo.replaceAll('.', ',');
}

/// Registrazione o modifica di un'entrata, un'uscita o un trasferimento.
///
/// L'importo si compone con il tastierino invece che con la tastiera di
/// sistema: resta sempre visibile, e non copre i conti e le categorie.
class NewTransactionSheet extends ConsumerStatefulWidget {
  /// Il movimento da modificare. Senza, il foglio ne crea uno nuovo.
  final TransactionModel? movimento;

  const NewTransactionSheet({super.key, this.movimento});

  @override
  ConsumerState<NewTransactionSheet> createState() =>
      _NewTransactionSheetState();
}

class _NewTransactionSheetState extends ConsumerState<NewTransactionSheet> {
  static final NumberFormat _migliaia = NumberFormat.decimalPattern('it_IT');

  final _descrizione = TextEditingController();
  final _nota = TextEditingController();
  String _tipo = 'expense';

  /// Cifre come le ha digitate l'utente, con la virgola se c'è: «62,4».
  String _cifre = '';
  String? _conto;
  String? _destinazione;
  String? _categoria;
  DateTime _data = DateTime.now();
  bool _salvataggio = false;
  String? _errore;

  TransactionModel? get _originale => widget.movimento;
  bool get _modifica => widget.movimento != null;

  @override
  void initState() {
    super.initState();
    final conti = ref.read(activeAccountsProvider);
    // Si parte dal conto già selezionato nel filtro, o dal primo: è quasi
    // sempre quello giusto, ed evita una scelta in più a ogni spesa.
    _conto = ref.read(selectedAccountProvider) ??
        (conti.isNotEmpty ? conti.first.id : null);

    final m = widget.movimento;
    if (m != null) {
      _tipo =
          const {'income', 'expense', 'transfer'}.contains(m.transactionType)
              ? m.transactionType
              : 'expense';
      _cifre = cifrePerImporto(m.amount);
      _conto = m.accountId ?? _conto;
      _destinazione = m.transferAccountId;
      _categoria = m.categoryId;
      _data = m.transactionDate;
      _descrizione.text = m.title;
      // Senza una descrizione separata si parte dal nome: per i movimenti
      // della banca è la causale completa, e resta anche se il nome si
      // accorcia in «Esselunga».
      final nota = m.note?.trim() ?? '';
      _nota.text = nota.isNotEmpty ? nota : m.title;
    }
  }

  @override
  void dispose() {
    _descrizione.dispose();
    _nota.dispose();
    super.dispose();
  }

  double get _importo => double.tryParse(_cifre.replaceAll(',', '.')) ?? 0;

  String get _importoMostrato {
    if (_cifre.isEmpty) return '0,00';
    final parti = _cifre.split(',');
    final intero = int.tryParse(parti[0].isEmpty ? '0' : parti[0]) ?? 0;
    final testo = _migliaia.format(intero);
    return parti.length > 1 ? '$testo,${parti[1]}' : testo;
  }

  void _tasto(String tasto) {
    setState(() {
      _errore = null;
      if (tasto == '⌫') {
        if (_cifre.isNotEmpty) _cifre = _cifre.substring(0, _cifre.length - 1);
        return;
      }
      if (tasto == ',') {
        if (!_cifre.contains(',')) _cifre = _cifre.isEmpty ? '0,' : '$_cifre,';
        return;
      }
      final parti = _cifre.split(',');
      if (parti.length == 2) {
        if (parti[1].length < 2) _cifre += tasto;
        return;
      }
      if (_cifre.length >= 7) return;
      _cifre = _cifre == '0' ? tasto : _cifre + tasto;
    });
  }

  void _cambiaTipo(String tipo) {
    final conti = ref.read(activeAccountsProvider);
    final m = _originale;
    setState(() {
      _tipo = tipo;
      _errore = null;
      // Tornando al tipo di partenza torna anche la sua categoria.
      _categoria = m != null && tipo == m.transactionType ? m.categoryId : null;
      if (tipo != 'transfer') {
        _destinazione = null;
        return;
      }
      // Un'entrata che diventa trasferimento è un trasferimento in arrivo:
      // il conto su cui era registrata è la destinazione, e i soldi escono
      // da un altro conto. Una spesa invece esce da dov'era.
      if (m != null && m.transactionType == 'income' && m.accountId != null) {
        _destinazione = m.accountId;
        final altri = conti.where((c) => c.id != m.accountId);
        _conto = altri.isEmpty ? null : altri.first.id;
      }
    });
  }

  Future<void> _scegliData() async {
    final adesso = DateTime.now();
    final scelta = await showDatePicker(
      context: context,
      initialDate: _data.isBefore(kMovimentiDal) ? kMovimentiDal : _data,
      // Prima di quel giorno il backend non accetta movimenti.
      firstDate: kMovimentiDal,
      lastDate: DateTime(adesso.year + 1, 12, 31),
    );
    if (scelta != null) setState(() => _data = scelta);
  }

  Future<void> _salva() async {
    if (_importo <= 0) {
      setState(() => _errore = 'Inserisci un importo.');
      return;
    }
    if (_tipo == 'transfer' && (_conto == null || _destinazione == null)) {
      setState(() => _errore = 'Scegli il conto di partenza e quello di '
          'destinazione.');
      return;
    }
    var descrizione = _descrizione.text.trim();
    if (descrizione.isEmpty) {
      if (_tipo != 'transfer') {
        setState(
            () => _errore = 'Scrivi un nome, per esempio quello del negozio.');
        return;
      }
      descrizione = 'Giroconto';
    }

    setState(() {
      _salvataggio = true;
      _errore = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      final m = _originale;
      var altri = 0;
      if (m != null) {
        final nota = _nota.text.trim();
        final dati = await api.updateTransaction(m.id, {
          'merchant': descrizione,
          'amount': _importo,
          'transaction_type': _tipo,
          'date': isoGiorno(_data),
          'description': nota.isEmpty ? null : nota,
          if (_conto != null) 'account_id': _conto,
          if (_tipo == 'transfer') 'transfer_account_id': _destinazione,
          // La categoria si manda solo se l'utente l'ha cambiata. Se l'ha
          // persa cambiando tipo, si lascia decidere al backend, che prova
          // le regole dell'esercente.
          if (_tipo != 'transfer' &&
              _categoria != m.categoryId &&
              !(_categoria == null && _tipo != m.transactionType))
            'category_id': _categoria,
        });
        altri = _altriAggiornati(dati);
      } else {
        final risposta = await api.createTransaction(
          amount: _importo,
          description: descrizione,
          transactionType: _tipo,
          transactionDate: _data,
          accountId: _conto,
          transferAccountId: _tipo == 'transfer' ? _destinazione : null,
        );

        // Il backend assegna la categoria in un secondo passaggio: alla
        // creazione accetta solo la categorizzazione automatica.
        final id = (risposta['data'] as Map?)?['id'] as String?;
        if (_categoria != null && id != null) {
          final esito = await api.updateTransactionCategory(id, _categoria!);
          altri = _altriAggiornati(
              (esito['data'] as Map?)?.cast<String, dynamic>());
        }
      }

      aggiornaDopoMovimento(ref);
      if (mounted) Navigator.of(context).pop(_salvatoConAltri(altri));
    } catch (e) {
      if (mounted) {
        setState(() {
          _salvataggio = false;
          _errore = savyErrorMessage(
              e, 'Non sono riuscito a salvare il movimento. Riprova.');
        });
      }
    }
  }

  Future<void> _elimina() async {
    final m = _originale!;
    final conferma = await savyConfirm(
      context,
      title: 'Eliminare il movimento?',
      message: '«${m.title}» sparisce dall\'elenco e dai saldi. '
          'L\'operazione non si annulla.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!conferma || !mounted) return;

    setState(() => _salvataggio = true);
    try {
      await ref.read(apiClientProvider).deleteTransaction(m.id);
      aggiornaDopoMovimento(ref);
      if (mounted) Navigator.of(context).pop(_eliminato);
    } catch (e) {
      if (mounted) {
        setState(() {
          _salvataggio = false;
          _errore = savyErrorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final conti = ref.watch(activeAccountsProvider);
    final categorie = (ref.watch(categoriesProvider).valueOrNull ?? const [])
        .whereType<Map>()
        .map((c) => c.cast<String, dynamic>())
        .where((c) => (c['category_type'] ?? 'expense') == _tipo)
        .toList(growable: false);

    final colore = switch (_tipo) {
      'income' => p.positive,
      'expense' => p.negative,
      _ => p.ink,
    };
    final segno = switch (_tipo) {
      'income' => '+',
      'expense' => '−',
      _ => '',
    };
    final nomeTipo = switch (_tipo) {
      'income' => 'entrata',
      'transfer' => 'trasferimento',
      _ => 'spesa',
    };
    final origine = _originale?.source;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            SavyLink(
              label: 'Annulla',
              color: p.ink3,
              fontSize: 14.5,
              onTap: () => Navigator.of(context).pop(),
            ),
            Expanded(
              child: Text(
                _modifica ? 'Modifica movimento' : 'Nuovo movimento',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
            ),
            SavyLink(
              label: 'Salva',
              fontSize: 14.5,
              onTap: _salvataggio ? null : _salva,
            ),
          ],
        ),
        // Appena aperto si deve capire che movimento è, senza scorrere fino
        // ai campi: il nome intero e, se è altro, la causale.
        if (_originale != null) ...[
          const SizedBox(height: 14),
          Text(
            _originale!.title,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: p.ink,
              height: 1.35,
            ),
          ),
          if ((_originale!.note ?? '').trim().isNotEmpty &&
              _originale!.note!.trim() != _originale!.title.trim()) ...[
            const SizedBox(height: 4),
            Text(
              _originale!.note!.trim(),
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: p.ink2, height: 1.4),
            ),
          ],
        ],
        if (origine == 'bank' || origine == 'file') ...[
          const SizedBox(height: 6),
          Text(
            origine == 'bank'
                ? 'Arrivato dalla banca. Le modifiche restano: la prossima '
                    'sincronizzazione non lo riscarica.'
                : 'Importato da un estratto conto. Le modifiche restano anche '
                    'se reimporti lo stesso file.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 12, color: p.ink3, height: 1.4),
          ),
        ],
        const SizedBox(height: 14),
        SavySegmented<String>(
          value: _tipo,
          segments: [
            SavySegment('income', 'Entrata', selectedColor: p.positive),
            SavySegment('expense', 'Uscita', selectedColor: p.negative),
            // Con un conto solo non c'è dove trasferire.
            if (conti.length > 1 || _tipo == 'transfer')
              const SavySegment('transfer', 'Trasferimento',
                  selectedColor: AppColors.primary),
          ],
          onChanged: _cambiaTipo,
        ),
        const SizedBox(height: 18),
        Text(
          _tipo == 'transfer'
              ? 'IMPORTO DA TRASFERIRE'
              : nomeTipo == 'spesa'
                  ? 'USCITA'
                  : 'ENTRATA',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 12,
            letterSpacing: 0.8,
            color: p.ink3,
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '$segno$_importoMostrato €',
            style: TextStyle(
              fontSize: 50,
              fontWeight: FontWeight.w700,
              letterSpacing: -2.2,
              height: 1.15,
              color: colore,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 14),
        _Tastierino(onTasto: _tasto),
        const SizedBox(height: 18),
        if (conti.length > 1) ...[
          SavyFieldLabel(_tipo == 'transfer' ? 'Conto di partenza' : 'Conto'),
          _SceltaConto(
            selezionato: _conto,
            onScelta: (id) => setState(() {
              _conto = id;
              // Un giro su se stesso non ha senso.
              if (_destinazione == id) _destinazione = null;
            }),
          ),
          const SizedBox(height: 14),
        ],
        if (_tipo == 'transfer') ...[
          const SavyFieldLabel('Conto di destinazione'),
          _SceltaConto(
            selezionato: _destinazione,
            escludi: _conto,
            onScelta: (id) => setState(() => _destinazione = id),
          ),
          const SizedBox(height: 6),
          Text(
            'Soldi spostati fra i tuoi conti: non contano né come spesa né '
            'come entrata.',
            style: TextStyle(fontSize: 12, color: p.ink3, height: 1.4),
          ),
          const SizedBox(height: 14),
        ] else ...[
          const SavyFieldLabel('Categoria'),
          if (categorie.isEmpty)
            Text(
              'Nessuna categoria di questo tipo: ci pensa la '
              'categorizzazione automatica.',
              style: TextStyle(fontSize: 13, color: p.ink3, height: 1.4),
            )
          else
            _GrigliaCategorie(
              categorie: categorie,
              selezionata: _categoria,
              // Toccare di nuovo quella scelta la toglie: il movimento
              // torna alla categorizzazione automatica.
              onScelta: (id) =>
                  setState(() => _categoria = _categoria == id ? null : id),
            ),
          const SizedBox(height: 18),
        ],
        SavyFieldGroup(
          children: [
            SavyFieldRow(
              label: 'Nome',
              child: TextField(
                controller: _descrizione,
                textAlign: TextAlign.right,
                // Va a capo invece di tagliarsi: le causali della banca sono
                // lunghe, e si deve leggere tutto. Il tasto invio chiude.
                maxLines: null,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.done,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(fontSize: 15, color: p.ink),
                decoration: savyBareInput(
                  context,
                  hint: _tipo == 'transfer' ? 'Giroconto' : 'Es. Esselunga',
                ),
              ),
            ),
            if (_modifica)
              SavyFieldRow(
                label: 'Descrizione',
                child: TextField(
                  controller: _nota,
                  textAlign: TextAlign.right,
                  maxLines: null,
                  textCapitalization: TextCapitalization.sentences,
                  style: TextStyle(fontSize: 15, color: p.ink),
                  decoration: savyBareInput(context, hint: 'Facoltativa'),
                ),
              ),
            SavyFieldRow(
              label: 'Data',
              onTap: _scegliData,
              child: Text(
                _isOggi(_data)
                    ? 'Oggi'
                    : '${Fmt.dayMonth(_data)} ${_data.year}',
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 15, color: p.ink),
              ),
            ),
          ],
        ),
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(
            _errore!,
            style: TextStyle(fontSize: 13, color: p.negative),
          ),
        ],
        const SizedBox(height: 18),
        SavyPrimaryButton(
          label: _modifica
              ? 'Salva modifiche · ${Fmt.euro(_importo, mask: false)}'
              : 'Salva $nomeTipo · ${Fmt.euro(_importo, mask: false)}',
          loading: _salvataggio,
          onPressed: _salva,
        ),
        if (_modifica && _originale?.source == 'bank') ...[
          const SizedBox(height: 12),
          Center(
            child: SavyLink(
              label: 'Dati originali della banca',
              fontSize: 13.5,
              onTap: () => showSavySheet<void>(
                context,
                builder: (_) => _DatiBanca(movimentoId: _originale!.id),
              ),
            ),
          ),
        ],
        if (_modifica) ...[
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: _salvataggio ? null : _elimina,
            style: TextButton.styleFrom(foregroundColor: p.negative),
            icon: const Icon(Icons.delete_outline_rounded, size: 18),
            label: const Text('Elimina movimento'),
          ),
        ],
      ],
    );
  }

  static bool _isOggi(DateTime d) {
    final o = DateTime.now();
    return d.year == o.year && d.month == o.month && d.day == o.day;
  }
}

/// Il movimento così come l'ha mandato la banca, campo per campo.
///
/// Quando la descrizione sembra incompleta, qui si vede se la banca ha
/// scritto altro o se il testo si ferma già da lei.
class _DatiBanca extends ConsumerWidget {
  final String movimentoId;

  const _DatiBanca({required this.movimentoId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    return FutureBuilder<Map<String, dynamic>>(
      future: ref.read(apiClientProvider).getTransactionBankData(movimentoId),
      builder: (context, stato) {
        final Widget corpo;
        String? testo;
        if (stato.connectionState != ConnectionState.done) {
          corpo = const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
          );
        } else if (stato.hasError) {
          corpo = Text(
            savyErrorMessage(stato.error!, 'Non riesco a leggere i dati.'),
            style: TextStyle(fontSize: 14, color: p.negative),
          );
        } else if (stato.data?['bank_data'] == null) {
          corpo = Text(
            'Per questo movimento Savy non ha ancora i dati della banca. '
            'Arrivano alla prossima sincronizzazione riuscita, se la banca '
            'rimanda il movimento: tocca «Aggiorna i movimenti ora» in '
            'Impostazioni › Collegamento banca.',
            style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
          );
        } else {
          testo = const JsonEncoder.withIndent('  ')
              .convert(stato.data!['bank_data']);
          corpo = Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: p.chip,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SelectableText(
              testo,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 12.5,
                height: 1.4,
                color: p.ink,
              ),
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SavySheetHeader(
              title: stato.data?['bank'] != null
                  ? 'Dati originali · ${stato.data!['bank']}'
                  : 'Dati originali della banca',
            ),
            corpo,
            if (testo != null) ...[
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: testo!));
                  if (context.mounted) savySnack(context, 'Dati copiati');
                },
                icon: const Icon(Icons.copy_rounded, size: 18),
                label: const Text('Copia'),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _Tastierino extends StatelessWidget {
  final ValueChanged<String> onTasto;

  const _Tastierino({required this.onTasto});

  static const _tasti = [
    '1', '2', '3', //
    '4', '5', '6', //
    '7', '8', '9', //
    ',', '0', '⌫',
  ];

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return LayoutBuilder(
      builder: (context, vincoli) {
        final larghezza = (vincoli.maxWidth - 16) / 3;
        return Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final t in _tasti)
              SizedBox(
                width: larghezza,
                child: Material(
                  color: p.background,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: p.stroke),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => onTasto(t),
                    child: SizedBox(
                      height: 52,
                      child: Center(
                        child: t == '⌫'
                            ? Icon(
                                Icons.backspace_outlined,
                                size: 21,
                                color: p.ink,
                                semanticLabel: 'Cancella',
                              )
                            : Text(
                                t,
                                style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink,
                                ),
                              ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _SceltaConto extends ConsumerWidget {
  final String? selezionato;
  final String? escludi;
  final ValueChanged<String> onScelta;

  const _SceltaConto({
    required this.selezionato,
    required this.onScelta,
    this.escludi,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final conti = ref
        .watch(activeAccountsProvider)
        .where((c) => c.id != escludi)
        .toList(growable: false);

    return SizedBox(
      height: 42,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: conti.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (context, i) => SavyChoiceChip(
          label: conti[i].name,
          swatch: conti[i].displayColor,
          selected: conti[i].id == selezionato,
          onTap: () => onScelta(conti[i].id),
        ),
      ),
    );
  }
}

class _GrigliaCategorie extends StatelessWidget {
  final List<Map<String, dynamic>> categorie;
  final String? selezionata;
  final ValueChanged<String> onScelta;

  const _GrigliaCategorie({
    required this.categorie,
    required this.selezionata,
    required this.onScelta,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return LayoutBuilder(
      builder: (context, vincoli) {
        final larghezza = (vincoli.maxWidth - 3 * 8) / 4;
        return Wrap(
          spacing: 8,
          runSpacing: 12,
          children: [
            for (final c in categorie)
              SizedBox(
                width: larghezza,
                child: _VoceCategoria(
                  nome: c['name']?.toString() ?? 'Categoria',
                  icona: CategoryIcons.of(c['icon'] as String?),
                  colore: Fmt.hexColor(c['color'] as String?,
                      fallback: AppColors.primary),
                  // Senza nessuna scelta le tessere restano tutte piene:
                  // attenuarle farebbe sembrare che manchi qualcosa.
                  attenuata: selezionata != null && selezionata != c['id'],
                  scelta: selezionata == c['id'],
                  sfondo: p.surface,
                  onTap: () => onScelta(c['id'].toString()),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _VoceCategoria extends StatelessWidget {
  final String nome;
  final IconData icona;
  final Color colore;
  final bool attenuata;
  final bool scelta;
  final Color sfondo;
  final VoidCallback onTap;

  const _VoceCategoria({
    required this.nome,
    required this.icona,
    required this.colore,
    required this.attenuata,
    required this.scelta,
    required this.sfondo,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Semantics(
      button: true,
      selected: scelta,
      label: nome,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(
          children: [
            AnimatedOpacity(
              duration: const Duration(milliseconds: 150),
              opacity: attenuata ? 0.42 : 1,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: colore,
                  borderRadius: BorderRadius.circular(18),
                  // Anello attorno alla tessera scelta: prima il colore,
                  // poi uno stacco del colore del foglio sopra.
                  boxShadow: scelta
                      ? [
                          BoxShadow(color: colore, spreadRadius: 5.5),
                          BoxShadow(color: sfondo, spreadRadius: 3),
                        ]
                      : null,
                ),
                child: Icon(icona, color: Colors.white, size: 24),
              ),
            ),
            const SizedBox(height: 7),
            Text(
              nome,
              maxLines: 2,
              textAlign: TextAlign.center,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                height: 1.2,
                color: attenuata ? p.ink3 : p.ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
