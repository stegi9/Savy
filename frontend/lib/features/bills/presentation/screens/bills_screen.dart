import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/bill_schedule.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

/// Bollette ricorrenti: prima quelle che scadono entro una settimana.
class BillsScreen extends ConsumerWidget {
  const BillsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(privacyProvider);
    final billsAsync = ref.watch(billsProvider);

    return Scaffold(
      body: SavyBackground(
        washes: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(billsProvider),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              kSavyGutter,
              MediaQuery.paddingOf(context).top,
              kSavyGutter,
              savyBottomSpace(context),
            ),
            children: [
              SavyTopBar(
                title: 'Bollette',
                action: SavyPillButton(
                  label: '+ Nuova',
                  onTap: () => _modulo(context),
                ),
              ),
              ...billsAsync.when(
                loading: () => const [SavyLoading()],
                error: (_, __) => [
                  SavyErrorState(onRetry: () => ref.invalidate(billsProvider)),
                ],
                data: (bills) {
                  if (bills.isEmpty) {
                    return [
                      SavyEmptyState(
                        icon: Icons.receipt_long_outlined,
                        title: 'Nessuna bolletta',
                        message: 'Aggiungi affitto, luce, telefono e '
                            'abbonamenti: li ritrovi in ordine di scadenza.',
                        action: SavyPrimaryButton(
                          label: 'Nuova bolletta',
                          onPressed: () => _modulo(context),
                        ),
                      ),
                    ];
                  }
                  final scadenze = bills
                      .whereType<Map>()
                      .map((b) => BillDue.of(b.cast<String, dynamic>()))
                      .toList()
                    ..sort((a, b) => a.days.compareTo(b.days));
                  final presto = scadenze.where((b) => b.days <= 7).toList();
                  final poi = scadenze.where((b) => b.days > 7).toList();
                  double somma(List<BillDue> l) =>
                      l.fold(0, (s, b) => s + b.amount);

                  return [
                    _Riepilogo(
                      prestoTotale: somma(presto),
                      prestoNumero: presto.length,
                      meseTotale: somma(scadenze),
                      meseNumero: scadenze.length,
                    ),
                    if (presto.isNotEmpty) ...[
                      SavySectionLabel('In scadenza', color: context.savy.warn),
                      _Cronologia(
                        bollette: presto,
                        onTap: (b) => _azioni(context, ref, b),
                      ),
                    ],
                    if (poi.isNotEmpty) ...[
                      const SavySectionLabel('Più avanti'),
                      _ElencoCompatto(
                        bollette: poi,
                        onTap: (b) => _azioni(context, ref, b),
                      ),
                    ],
                    const SizedBox(height: 14),
                    SavyDashedButton(
                      title: 'Nuova bolletta',
                      subtitle: 'Ricorrenza mensile',
                      onTap: () => _modulo(context),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _modulo(BuildContext context, [BillDue? bolletta]) async {
    final salvata = await showSavySheet<bool>(
      context,
      builder: (_) => _ModuloBolletta(bolletta: bolletta),
    );
    if (salvata == true && context.mounted) {
      savySnack(context,
          bolletta == null ? 'Bolletta aggiunta' : 'Bolletta aggiornata');
    }
  }

  Future<void> _azioni(BuildContext context, WidgetRef ref, BillDue b) async {
    final scelta = await showSavySheet<String>(
      context,
      builder: (sheetContext) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SavySheetHeader(title: b.name),
          Text(
            '${Fmt.euro(b.amount)} · scade il ${Fmt.dayMonth(b.date)}',
            style: TextStyle(fontSize: 13.5, color: sheetContext.savy.ink2),
          ),
          const SizedBox(height: 8),
          SavySheetAction(
            icon: Icons.check_circle_outline_rounded,
            label: 'Registra il pagamento',
            color: sheetContext.savy.positive,
            onTap: () => Navigator.pop(sheetContext, 'paga'),
          ),
          SavySheetAction(
            icon: Icons.edit_outlined,
            label: 'Modifica',
            onTap: () => Navigator.pop(sheetContext, 'modifica'),
          ),
          SavySheetAction(
            icon: Icons.delete_outline_rounded,
            label: 'Elimina',
            color: AppColors.negative,
            onTap: () => Navigator.pop(sheetContext, 'elimina'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (scelta) {
      case 'paga':
        await _registraPagamento(context, ref, b);
      case 'modifica':
        await _modulo(context, b);
      case 'elimina':
        await _elimina(context, ref, b);
    }
  }

  Future<void> _elimina(BuildContext context, WidgetRef ref, BillDue b) async {
    final conferma = await savyConfirm(
      context,
      title: 'Eliminare «${b.name}»?',
      message: 'La ricorrenza sparisce. I pagamenti già registrati restano '
          'tra i movimenti.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!conferma) return;

    try {
      await ref.read(apiClientProvider).deleteBill(b.id);
      ref.invalidate(billsProvider);
      ref.invalidate(dashboardDataProvider);
      if (context.mounted) savySnack(context, 'Bolletta eliminata');
    } catch (e) {
      if (context.mounted) {
        savySnack(context, savyErrorMessage(e), error: true);
      }
    }
  }

  Future<void> _registraPagamento(
      BuildContext context, WidgetRef ref, BillDue b) async {
    try {
      await ref.read(apiClientProvider).createTransaction(
            amount: b.amount,
            description: 'Pagamento ${b.name}',
            transactionType: 'expense',
            accountId: ref.read(selectedAccountProvider),
          );
      ref.invalidate(billsProvider);
      ref.invalidate(dashboardDataProvider);
      ref.invalidate(transactionsProvider);
      ref.read(accountsProvider.notifier).refresh();
      if (context.mounted) {
        savySnack(context, 'Pagamento di ${Fmt.euro(b.amount)} registrato');
      }
    } catch (e) {
      if (context.mounted) {
        savySnack(context, savyErrorMessage(e), error: true);
      }
    }
  }
}

class _Riepilogo extends StatelessWidget {
  final double prestoTotale;
  final int prestoNumero;
  final double meseTotale;
  final int meseNumero;

  const _Riepilogo({
    required this.prestoTotale,
    required this.prestoNumero,
    required this.meseTotale,
    required this.meseNumero,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;

    Widget riquadro({
      required String titolo,
      required String importo,
      required String nota,
      required Color sfondo,
      required Color bordo,
      required Color coloreTitolo,
    }) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: sfondo,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: bordo),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              titolo.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.5,
                color: coloreTitolo,
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                importo,
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.7,
                  color: p.ink,
                ),
              ),
            ),
            Text(nota, style: TextStyle(fontSize: 12, color: p.ink2)),
          ],
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: riquadro(
            titolo: 'Entro 7 giorni',
            importo: Fmt.euro(prestoTotale),
            nota: prestoNumero == 1 ? '1 bolletta' : '$prestoNumero bollette',
            sfondo: p.warn.withValues(alpha: 0.12),
            bordo: p.warn.withValues(alpha: 0.3),
            coloreTitolo: p.warn,
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: riquadro(
            titolo: 'Totale mese',
            importo: Fmt.euro(meseTotale),
            nota: meseNumero == 1 ? '1 ricorrenza' : '$meseNumero ricorrenze',
            sfondo: p.surface,
            bordo: p.stroke,
            coloreTitolo: p.ink3,
          ),
        ),
      ],
    );
  }
}

class _Cronologia extends StatelessWidget {
  final List<BillDue> bollette;
  final ValueChanged<BillDue> onTap;

  const _Cronologia({required this.bollette, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Stack(
      children: [
        Positioned(
          left: 7,
          top: 6,
          bottom: 18,
          child: Container(width: 2, color: p.stroke),
        ),
        Column(
          children: [
            for (final b in bollette)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 20, right: 10),
                      child: Container(
                        width: 16,
                        height: 16,
                        decoration: BoxDecoration(
                          color: p.warn,
                          shape: BoxShape.circle,
                          border: Border.all(color: p.background, width: 3),
                        ),
                      ),
                    ),
                    Expanded(
                      child: SavyCard(
                        padding: const EdgeInsets.all(15),
                        border: Border.all(color: p.warn, width: 1.5),
                        shadow: [
                          BoxShadow(
                            color: p.warn.withValues(alpha: 0.18),
                            blurRadius: 24,
                            offset: const Offset(0, 8),
                          ),
                        ],
                        onTap: () => onTap(b),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                SavyBadge(
                                    text: b.countdown,
                                    color: p.warn,
                                    filled: true),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    Fmt.dayMonth(b.date),
                                    style:
                                        TextStyle(fontSize: 12, color: p.ink3),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Row(
                              children: [
                                SavyIconTile(
                                  icon: b.style.icon,
                                  color: b.style.color,
                                  size: 40,
                                  radius: 13,
                                  iconSize: 20,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        b.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.ink,
                                        ),
                                      ),
                                      Text(
                                        _meta(b),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                            fontSize: 12, color: p.ink3),
                                      ),
                                    ],
                                  ),
                                ),
                                Text(
                                  Fmt.euro(b.amount),
                                  style: TextStyle(
                                    fontSize: 17,
                                    fontWeight: FontWeight.w700,
                                    color: p.ink,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

String _meta(BillDue b) =>
    b.provider == null ? b.style.label : '${b.style.label} · ${b.provider}';

class _ElencoCompatto extends StatelessWidget {
  final List<BillDue> bollette;
  final ValueChanged<BillDue> onTap;

  const _ElencoCompatto({required this.bollette, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return SavyCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: [
          for (var i = 0; i < bollette.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.stroke),
            InkWell(
              onTap: () => onTap(bollette[i]),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                child: Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: p.chip,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            '${bollette[i].date.day}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: 1,
                              color: p.ink,
                            ),
                          ),
                          Text(
                            Fmt.monthShort(bollette[i].date.month)
                                .toUpperCase(),
                            style: TextStyle(
                                fontSize: 8.5, height: 1.3, color: p.ink3),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            bollette[i].name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: p.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  color: bollette[i].style.color,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  _meta(bollette[i]),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      TextStyle(fontSize: 11.5, color: p.ink3),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    Text(
                      Fmt.euro(bollette[i].amount),
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _ModuloBolletta extends ConsumerStatefulWidget {
  final BillDue? bolletta;

  const _ModuloBolletta({this.bolletta});

  @override
  ConsumerState<_ModuloBolletta> createState() => _ModuloBollettaState();
}

class _ModuloBollettaState extends ConsumerState<_ModuloBolletta> {
  late final TextEditingController _nome;
  late final TextEditingController _fornitore;
  late final TextEditingController _importo;
  late final TextEditingController _giorno;
  late String _categoria;
  bool _salvataggio = false;
  String? _errore;

  bool get _modifica => widget.bolletta != null;

  @override
  void initState() {
    super.initState();
    final b = widget.bolletta;
    _nome = TextEditingController(text: b?.name ?? '');
    _fornitore = TextEditingController(text: b?.provider ?? '');
    _importo = TextEditingController(
      text: b == null ? '' : b.amount.toStringAsFixed(2).replaceAll('.', ','),
    );
    _giorno = TextEditingController(text: b?.bill['due_day']?.toString() ?? '');
    _categoria = b?.category ?? 'energy';
  }

  @override
  void dispose() {
    _nome.dispose();
    _fornitore.dispose();
    _importo.dispose();
    _giorno.dispose();
    super.dispose();
  }

  Future<void> _salva() async {
    final nome = _nome.text.trim();
    final importo = Fmt.parseAmount(_importo.text);
    final giorno = int.tryParse(_giorno.text.trim());
    if (nome.isEmpty) {
      setState(() => _errore = 'Dai un nome alla bolletta.');
      return;
    }
    if (importo == null || importo <= 0) {
      setState(() => _errore = 'Inserisci l\'importo, anche stimato.');
      return;
    }
    if (giorno == null || giorno < 1 || giorno > 31) {
      setState(() => _errore = 'Il giorno di scadenza va da 1 a 31.');
      return;
    }
    final fornitore =
        _fornitore.text.trim().isEmpty ? null : _fornitore.text.trim();

    setState(() {
      _salvataggio = true;
      _errore = null;
    });

    try {
      final api = ref.read(apiClientProvider);
      if (_modifica) {
        await api.updateBill(widget.bolletta!.id, {
          'name': nome,
          'amount': importo,
          'due_day': giorno,
          'category': _categoria,
          'provider': fornitore,
        });
      } else {
        await api.createBill(
          name: nome,
          amount: importo,
          dueDay: giorno,
          category: _categoria,
          provider: fornitore,
        );
      }
      ref.invalidate(billsProvider);
      ref.invalidate(dashboardDataProvider);
      if (mounted) Navigator.pop(context, true);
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
    TextStyle stile() => TextStyle(fontSize: 15, color: p.ink);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SavySheetHeader(
            title: _modifica ? 'Modifica bolletta' : 'Nuova bolletta'),
        SavyFieldGroup(
          children: [
            SavyFieldRow(
              label: 'Nome',
              child: TextField(
                controller: _nome,
                autofocus: !_modifica,
                textAlign: TextAlign.right,
                textCapitalization: TextCapitalization.sentences,
                style: stile(),
                decoration: savyBareInput(context, hint: 'Es. Affitto'),
              ),
            ),
            SavyFieldRow(
              label: 'Fornitore',
              child: TextField(
                controller: _fornitore,
                textAlign: TextAlign.right,
                textCapitalization: TextCapitalization.words,
                style: stile(),
                decoration: savyBareInput(context, hint: 'Facoltativo'),
              ),
            ),
            SavyFieldRow(
              label: 'Importo',
              child: TextField(
                controller: _importo,
                textAlign: TextAlign.right,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                style: stile(),
                decoration: savyBareInput(context, hint: '0,00 €'),
              ),
            ),
            SavyFieldRow(
              label: 'Giorno',
              child: TextField(
                controller: _giorno,
                textAlign: TextAlign.right,
                keyboardType: TextInputType.number,
                style: stile(),
                decoration: savyBareInput(context, hint: '15 di ogni mese'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const SavyFieldLabel('Tipo'),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final e in BillStyle.categorie.entries)
              SavyChoiceChip(
                label: e.value.label,
                swatch: e.value.color,
                selected: _categoria == e.key,
                onTap: () => setState(() => _categoria = e.key),
              ),
          ],
        ),
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
        ],
        const SizedBox(height: 20),
        SavyPrimaryButton(
          label: 'Salva bolletta',
          loading: _salvataggio,
          onPressed: _salva,
        ),
      ],
    );
  }
}
