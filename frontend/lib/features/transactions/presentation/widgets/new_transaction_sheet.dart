import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/category_icons.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

/// Apre il foglio del nuovo movimento e, se viene salvato, lo conferma.
Future<void> openNewTransaction(BuildContext context) async {
  final salvato = await showSavySheet<bool>(
    context,
    builder: (_) => const NewTransactionSheet(),
  );
  if (salvato == true && context.mounted) {
    savySnack(context, 'Movimento salvato');
  }
}

/// Registrazione di un'entrata, un'uscita o un trasferimento.
///
/// L'importo si compone con il tastierino invece che con la tastiera di
/// sistema: resta sempre visibile, e non copre i conti e le categorie.
class NewTransactionSheet extends ConsumerStatefulWidget {
  const NewTransactionSheet({super.key});

  @override
  ConsumerState<NewTransactionSheet> createState() =>
      _NewTransactionSheetState();
}

class _NewTransactionSheetState extends ConsumerState<NewTransactionSheet> {
  static final NumberFormat _migliaia = NumberFormat.decimalPattern('it_IT');

  final _descrizione = TextEditingController();
  String _tipo = 'expense';

  /// Cifre come le ha digitate l'utente, con la virgola se c'è: «62,4».
  String _cifre = '';
  String? _conto;
  String? _destinazione;
  String? _categoria;
  DateTime _data = DateTime.now();
  bool _salvataggio = false;
  String? _errore;

  @override
  void initState() {
    super.initState();
    final conti = ref.read(activeAccountsProvider);
    // Si parte dal conto già selezionato nel filtro, o dal primo: è quasi
    // sempre quello giusto, ed evita una scelta in più a ogni spesa.
    _conto = ref.read(selectedAccountProvider) ??
        (conti.isNotEmpty ? conti.first.id : null);
  }

  @override
  void dispose() {
    _descrizione.dispose();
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

  Future<void> _scegliData() async {
    final adesso = DateTime.now();
    final scelta = await showDatePicker(
      context: context,
      initialDate: _data,
      firstDate: DateTime(adesso.year - 5),
      lastDate: DateTime(adesso.year + 1, 12, 31),
    );
    if (scelta != null) setState(() => _data = scelta);
  }

  Future<void> _salva() async {
    if (_importo <= 0) {
      setState(() => _errore = 'Inserisci un importo.');
      return;
    }
    if (_tipo == 'transfer' && _destinazione == null) {
      setState(() => _errore = 'Scegli il conto di destinazione.');
      return;
    }
    var descrizione = _descrizione.text.trim();
    if (descrizione.isEmpty) {
      if (_tipo != 'transfer') {
        setState(() => _errore =
            'Scrivi una descrizione, per esempio il nome del negozio.');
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
        await api.updateTransactionCategory(id, _categoria!);
      }

      ref.invalidate(transactionsProvider);
      ref.invalidate(dashboardDataProvider);
      ref.invalidate(spendingReportProvider);
      // I saldi cambiano a ogni movimento.
      ref.read(accountsProvider.notifier).refresh();

      if (mounted) Navigator.of(context).pop(true);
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
                'Nuovo movimento',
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
        const SizedBox(height: 14),
        SavySegmented<String>(
          value: _tipo,
          segments: [
            SavySegment('income', 'Entrata', selectedColor: p.positive),
            SavySegment('expense', 'Uscita', selectedColor: p.negative),
            // Con un conto solo non c'è dove trasferire.
            if (conti.length > 1)
              const SavySegment('transfer', 'Trasferimento',
                  selectedColor: AppColors.primary),
          ],
          onChanged: (v) => setState(() {
            _tipo = v;
            _categoria = null;
            _errore = null;
            if (v != 'transfer') _destinazione = null;
          }),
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
              label: 'Descrizione',
              child: TextField(
                controller: _descrizione,
                textAlign: TextAlign.right,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(fontSize: 15, color: p.ink),
                decoration: savyBareInput(
                  context,
                  hint: _tipo == 'transfer' ? 'Giroconto' : 'Es. Esselunga',
                ),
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
          label: 'Salva $nomeTipo · ${Fmt.euro(_importo, mask: false)}',
          loading: _salvataggio,
          onPressed: _salva,
        ),
      ],
    );
  }

  static bool _isOggi(DateTime d) {
    final o = DateTime.now();
    return d.year == o.year && d.month == o.month && d.day == o.day;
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
