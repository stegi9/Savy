import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/privacy_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../data/models/account_model.dart';
import '../providers/accounts_provider.dart';

/// Gestione dei conti: elenco, creazione, modifica, archiviazione.
class AccountsScreen extends ConsumerStatefulWidget {
  /// Apre subito il modulo di creazione, per chi arriva da «Aggiungi conto».
  final bool openNew;

  const AccountsScreen({super.key, this.openNew = false});

  @override
  ConsumerState<AccountsScreen> createState() => _AccountsScreenState();
}

/// Elenco che comprende anche i conti chiusi.
///
/// Richiesta separata e a consumo: la lettura normale dei conti serve a ogni
/// schermata, mentre gli archiviati interessano solo a chi apre quel pannello.
final accountiArchiviatiProvider =
    FutureProvider.autoDispose<AccountsSummary>((ref) async {
  return ref.read(apiClientProvider).getAccounts(includeArchived: true);
});

class _AccountsScreenState extends ConsumerState<AccountsScreen> {
  bool _mostraArchiviati = false;

  @override
  void initState() {
    super.initState();
    if (widget.openNew) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _apriModulo();
      });
    }
  }

  Future<void> _apriModulo({Account? conto}) {
    return showSavySheet<void>(
      context,
      builder: (_) => _ModuloConto(conto: conto),
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(privacyProvider);
    final conti = ref.watch(accountsProvider);

    return Scaffold(
      body: SavyBackground(
        child: RefreshIndicator(
          onRefresh: () => ref.read(accountsProvider.notifier).refresh(),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              kSavyGutter,
              MediaQuery.paddingOf(context).top,
              kSavyGutter,
              savyBottomSpace(context),
            ),
            children: [
              SavyTopBar(
                title: 'I tuoi conti',
                action: SavyPillButton(label: '+ Nuovo', onTap: _apriModulo),
              ),
              ...conti.when(
                loading: () => const [SavyLoading()],
                error: (_, __) => [
                  SavyErrorState(
                    message:
                        'Non riesco a caricare i conti. Controlla la connessione.',
                    onRetry: () =>
                        ref.read(accountsProvider.notifier).refresh(),
                  ),
                ],
                data: (dati) {
                  final attivi =
                      dati.accounts.where((c) => !c.isArchived).toList();
                  return [
                    _SchedaPatrimonio(totale: dati.totalBalance, conti: attivi),
                    SavySectionLabel('Conti attivi · ${attivi.length}'),
                    for (final c in attivi)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _RigaConto(
                          conto: c,
                          onModifica: () => _apriModulo(conto: c),
                        ),
                      ),
                    const SizedBox(height: 2),
                    SavyDashedButton(
                      title: 'Aggiungi conto',
                      subtitle: 'Corrente, carta, contanti, risparmio o '
                          'investimento',
                      onTap: _apriModulo,
                    ),
                    const SizedBox(height: 20),
                    _PulsanteArchiviati(
                      aperto: _mostraArchiviati,
                      onTap: () => setState(
                          () => _mostraArchiviati = !_mostraArchiviati),
                    ),
                    if (_mostraArchiviati) const _ElencoArchiviati(),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SchedaPatrimonio extends StatelessWidget {
  final double totale;
  final List<Account> conti;

  const _SchedaPatrimonio({required this.totale, required this.conti});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    // Barrette proporzionali ai quattro saldi positivi più grandi: danno a
    // colpo d'occhio come è distribuito il patrimonio.
    final positivi = conti.where((c) => c.currentBalance > 0).toList()
      ..sort((a, b) => b.currentBalance.compareTo(a.currentBalance));
    final massimo = positivi.isEmpty ? 1.0 : positivi.first.currentBalance;

    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'PATRIMONIO TOTALE',
                  style: TextStyle(
                    fontSize: 12,
                    letterSpacing: 0.8,
                    color: p.ink3,
                  ),
                ),
                const SizedBox(height: 4),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    Fmt.euro(totale),
                    style: TextStyle(
                      fontSize: 34,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -1.2,
                      color: totale < 0 ? p.negative : p.ink,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                Text(
                  conti.any((c) => c.isInvestment)
                      ? 'Somma dei conti attivi, investimenti al valore di oggi'
                      : 'Somma dei conti attivi',
                  style: TextStyle(fontSize: 12.5, color: p.ink2),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final c in positivi.take(4))
                Container(
                  width: 10 + 36 * (c.currentBalance / massimo),
                  height: 7,
                  margin: const EdgeInsets.only(top: 4),
                  decoration: BoxDecoration(
                    color: c.displayColor,
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RigaConto extends StatelessWidget {
  final Account conto;
  final VoidCallback onModifica;

  const _RigaConto({required this.conto, required this.onModifica});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final rendimento = conto.isInvestment && conto.marketValue != null;
    final percentuale = conto.gainPercent;

    return SavyCard(
      glass: true,
      padding: const EdgeInsets.all(14),
      onTap: onModifica,
      child: Row(
        children: [
          SavyIconTile(
            text: conto.accountType == 'cash' ? '€' : Fmt.initials(conto.name),
            color: conto.displayColor,
            size: 44,
            radius: 14,
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  conto.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: p.ink,
                  ),
                ),
                Text(
                  conto.isInvestment
                      ? '${conto.typeLabel} · versati ${Fmt.euro(conto.bookBalance)}'
                      : conto.followsBank
                          ? '${conto.typeLabel} · saldo dalla banca'
                              '${conto.bankBalanceAt == null ? '' : ', ${_quando(conto.bankBalanceAt!)}'}'
                          : '${conto.typeLabel} · ${conto.transactionCount} '
                              '${conto.transactionCount == 1 ? 'movimento' : 'movimenti'}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.ink3),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                Fmt.euro(conto.currentBalance),
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: conto.currentBalance < 0 ? p.negative : p.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(height: 3),
              if (rendimento)
                Text(
                  '${Fmt.euro(conto.gain, signed: true)}'
                  '${percentuale == null ? '' : ' · ${_percento(percentuale)}'}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: conto.gain < 0 ? p.negative : p.positive,
                  ),
                )
              // I movimenti in Savy non tornano con il saldo della banca:
              // il saldo mostrato è giusto, ma i report contano qualcosa
              // di troppo o di meno. Si segnala qui, dove si vede subito.
              else if (conto.bankGap != 0)
                Text(
                  'Da controllare',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: p.warn,
                  ),
                )
              else
                const Text(
                  'Modifica',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: AppColors.primary,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// «oggi alle 10:30», «ieri alle 18:05», «12/09 alle 9:00».
String _quando(DateTime d, {DateTime? adesso}) {
  final ora = '${d.hour}:${d.minute.toString().padLeft(2, '0')}';
  final oggi = adesso ?? DateTime.now();
  final giorni = DateTime(oggi.year, oggi.month, oggi.day)
      .difference(DateTime(d.year, d.month, d.day))
      .inDays;
  if (giorni == 0) return 'oggi alle $ora';
  if (giorni == 1) return 'ieri alle $ora';
  String due(int n) => n.toString().padLeft(2, '0');
  return '${due(d.day)}/${due(d.month)} alle $ora';
}

/// «+4,2%», «−0,8%».
String _percento(double valore) {
  final testo = valore.abs().toStringAsFixed(1).replaceAll('.', ',');
  if (valore > 0) return '+$testo%';
  if (valore < 0) return '−$testo%';
  return '$testo%';
}

class _PulsanteArchiviati extends StatelessWidget {
  final bool aperto;
  final VoidCallback onTap;

  const _PulsanteArchiviati({required this.aperto, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.stroke),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          child: Row(
            children: [
              Icon(Icons.inventory_2_outlined, size: 18, color: p.ink3),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Conti archiviati',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: p.ink2,
                  ),
                ),
              ),
              Text(
                aperto ? 'Nascondi' : 'Mostra',
                style: TextStyle(fontSize: 12.5, color: p.ink3),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ElencoArchiviati extends ConsumerWidget {
  const _ElencoArchiviati();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final dati = ref.watch(accountiArchiviatiProvider);

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: dati.when(
        loading: () => const SavyLoading(),
        error: (_, __) => Text(
          'Non riesco a caricare i conti archiviati.',
          style: TextStyle(fontSize: 13, color: p.ink3),
        ),
        data: (s) {
          final archiviati = s.accounts.where((c) => c.isArchived).toList();
          if (archiviati.isEmpty) {
            return Padding(
              padding: const EdgeInsets.all(12),
              child: Text(
                'Nessun conto archiviato.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: p.ink3),
              ),
            );
          }
          return Column(
            children: [
              for (final c in archiviati)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  decoration: BoxDecoration(
                    color: p.chip,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      SavyIconTile(
                        text: Fmt.initials(c.name),
                        color: p.ink3,
                        foreground: p.surface,
                        size: 32,
                        radius: 10,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              c.name,
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: p.ink2,
                              ),
                            ),
                            Text(
                              'Archiviato · ${c.transactionCount} movimenti',
                              style: TextStyle(fontSize: 11.5, color: p.ink3),
                            ),
                          ],
                        ),
                      ),
                      SavyLink(
                        label: 'Riapri',
                        onTap: () async {
                          try {
                            await ref
                                .read(accountsProvider.notifier)
                                .archive(c.id, archived: false);
                            ref.invalidate(accountiArchiviatiProvider);
                          } catch (e) {
                            if (context.mounted) {
                              savySnack(context, savyErrorMessage(e),
                                  error: true);
                            }
                          }
                        },
                      ),
                    ],
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Modulo di creazione e modifica, in un foglio dal basso.
class _ModuloConto extends ConsumerStatefulWidget {
  final Account? conto;

  const _ModuloConto({this.conto});

  @override
  ConsumerState<_ModuloConto> createState() => _ModuloContoState();
}

/// Il saldo di partenza che fa risultare [saldoAttuale] come saldo di oggi.
///
/// Il modulo chiede quanto c'è adesso sul conto, ma Savy memorizza il saldo
/// di partenza e ci somma i movimenti. Salvare la cifra così com'era
/// spostava il saldo di tutto il totale dei movimenti: su un conto con la
/// banca collegata, 5.802,46 € scritti diventavano 3.955,02 € mostrati.
///
/// Si parte dal saldo dei movimenti e non da quello mostrato: per un
/// investimento il secondo è il valore di mercato, che non c'entra.
double saldoDiPartenzaPer(Account conto, double saldoAttuale) {
  final movimenti = conto.bookBalance - conto.initialBalance;
  return ((saldoAttuale - movimenti) * 100).round() / 100;
}

String _cifra(double valore) => valore.toStringAsFixed(2).replaceAll('.', ',');

class _ModuloContoState extends ConsumerState<_ModuloConto> {
  late final TextEditingController _nome;
  late final TextEditingController _saldo;
  late final TextEditingController _valore;

  /// Il valore com'era all'apertura: se non cambia non si rimanda, perché
  /// riscriverlo sposterebbe a oggi la sua data e i versamenti fatti nel
  /// frattempo non si sommerebbero più.
  late final String _valoreIniziale;
  late String _tipo;
  late Color _colore;
  bool _inCorso = false;
  String? _errore;

  bool get _modifica => widget.conto != null;
  bool get _investimento => _tipo == 'investment';

  /// Il saldo di questo conto lo dà la banca: il campo del saldo non
  /// avrebbe effetto su quello mostrato, e al suo posto c'è la spiegazione.
  bool get _segueBanca => widget.conto?.followsBank == true && !_investimento;

  @override
  void initState() {
    super.initState();
    final c = widget.conto;
    _nome = TextEditingController(text: c?.name ?? '');
    _saldo =
        TextEditingController(text: c != null ? _cifra(c.bookBalance) : '');
    _valoreIniziale =
        c != null && c.marketValue != null ? _cifra(c.currentBalance) : '';
    _valore = TextEditingController(text: _valoreIniziale);
    _tipo = c?.accountType ?? 'checking';
    _colore = c?.displayColor ?? const Color(0xFF176DA7);
  }

  @override
  void dispose() {
    _nome.dispose();
    _saldo.dispose();
    _valore.dispose();
    super.dispose();
  }

  double get _saldoNumerico => Fmt.parseAmount(_saldo.text) ?? 0;

  /// Il valore di mercato scritto, o null se il campo è vuoto.
  double? get _valoreNumerico => Fmt.parseAmount(_valore.text);

  Future<void> _salva() async {
    final nome = _nome.text.trim();
    if (nome.isEmpty) {
      setState(() => _errore = 'Dai un nome al conto.');
      return;
    }

    setState(() {
      _inCorso = true;
      _errore = null;
    });

    try {
      final notifier = ref.read(accountsProvider.notifier);
      if (_modifica) {
        await notifier.modifica(
          widget.conto!.id,
          name: nome,
          accountType: _tipo,
          // Con il saldo della banca il campo non c'è: si lascia il saldo
          // di partenza com'è, invece di ricalcolarlo da un campo nascosto.
          initialBalance: _segueBanca
              ? null
              : saldoDiPartenzaPer(widget.conto!, _saldoNumerico),
          color: Fmt.hex(_colore),
          marketValue: _valoreNumerico,
          setMarketValue:
              _investimento && _valore.text.trim() != _valoreIniziale,
        );
      } else {
        await notifier.create(
          name: nome,
          accountType: _tipo,
          initialBalance: _saldoNumerico,
          color: Fmt.hex(_colore),
          marketValue: _investimento ? _valoreNumerico : null,
        );
      }
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          _inCorso = false;
          _errore = savyErrorMessage(e);
        });
      }
    }
  }

  /// Porta il saldo dei movimenti a coincidere con quello della banca,
  /// spostando il saldo di partenza.
  Future<void> _allinea() async {
    final conto = widget.conto!;
    final conferma = await savyConfirm(
      context,
      title: 'Allineare i movimenti alla banca?',
      message: 'Il saldo di partenza di «${conto.name}» cambia di '
          '${Fmt.euro(-conto.bankGap, signed: true)}, così i movimenti in '
          'Savy tornano con il saldo della banca. Fallo se la differenza '
          'viene dal saldo di partenza. Se invece c\'è un movimento '
          'registrato due volte, cancellalo: allineando resterebbe nei '
          'report.',
      confirmLabel: 'Allinea',
    );
    if (!conferma) return;
    setState(() {
      _inCorso = true;
      _errore = null;
    });
    try {
      await ref.read(accountsProvider.notifier).modifica(
            conto.id,
            initialBalance: saldoDiPartenzaPer(conto, conto.currentBalance),
          );
      if (mounted) {
        Navigator.pop(context);
        savySnack(context, 'Movimenti allineati al saldo della banca');
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _inCorso = false;
          _errore = savyErrorMessage(e);
        });
      }
    }
  }

  Future<void> _archivia() async {
    final conto = widget.conto!;
    final conferma = await savyConfirm(
      context,
      title: 'Archiviare «${conto.name}»?',
      message: 'Il conto sparisce dall\'elenco e dal patrimonio totale, ma i '
          'suoi movimenti restano: i report sui mesi passati non cambiano. '
          'Puoi riaprirlo quando vuoi.',
      confirmLabel: 'Archivia',
    );
    if (!conferma) return;
    try {
      await ref.read(accountsProvider.notifier).archive(conto.id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _errore = savyErrorMessage(e));
    }
  }

  Future<void> _elimina() async {
    final conto = widget.conto!;
    final conferma = await savyConfirm(
      context,
      title: 'Eliminare «${conto.name}»?',
      message: 'Il conto non ha movimenti, quindi si può eliminare del tutto. '
          'L\'operazione non si annulla.',
      confirmLabel: 'Elimina',
      destructive: true,
    );
    if (!conferma) return;
    try {
      await ref.read(accountsProvider.notifier).delete(conto.id);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _errore = savyErrorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final nome = _nome.text.trim();
    final valore = _valoreNumerico;
    final mostrato = _segueBanca
        ? widget.conto!.currentBalance
        : _investimento && valore != null
            ? valore
            : _saldoNumerico;
    final data = widget.conto?.marketValueDate;
    final formatoImporto = [
      FilteringTextInputFormatter.allow(RegExp(r'^-?\d*[.,]?\d{0,2}')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SavySheetHeader(title: _modifica ? 'Modifica conto' : 'Nuovo conto'),
        // Anteprima dal vivo della scheda del conto.
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _colore,
            borderRadius: BorderRadius.circular(20),
            boxShadow: p.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                accountTypeLabels[_tipo] ?? 'Conto',
                style: const TextStyle(fontSize: 12, color: Color(0xD9FFFFFF)),
              ),
              const SizedBox(height: 2),
              Text(
                nome.isEmpty ? 'Nome del conto' : nome,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                Fmt.euro(mostrato),
                style: const TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: Colors.white,
                ),
              ),
              if (_investimento && valore != null)
                Text(
                  'Rendimento ${Fmt.euro(valore - _saldoNumerico, signed: true)}',
                  style:
                      const TextStyle(fontSize: 12.5, color: Color(0xD9FFFFFF)),
                ),
            ],
          ),
        ),
        const SizedBox(height: 18),
        const SavyFieldLabel('Nome del conto'),
        TextField(
          controller: _nome,
          autofocus: !_modifica,
          textCapitalization: TextCapitalization.words,
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(hintText: 'Es. Intesa Sanpaolo'),
        ),
        const SizedBox(height: 16),
        const SavyFieldLabel('Tipo'),
        LayoutBuilder(
          builder: (context, vincoli) {
            final larghezza = (vincoli.maxWidth - 8) / 2;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in accountTypeLabels.entries)
                  SizedBox(
                    width: larghezza,
                    child: SavyChoiceChip(
                      label: e.value,
                      expand: true,
                      selected: _tipo == e.key,
                      onTap: () => setState(() => _tipo = e.key),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        if (_segueBanca)
          _SaldoDallaBanca(
            conto: widget.conto!,
            onAllinea: _inCorso ? null : _allinea,
          )
        else ...[
          SavyFieldLabel(_investimento ? 'Versato finora' : 'Saldo attuale'),
          TextField(
            controller: _saldo,
            keyboardType: const TextInputType.numberWithOptions(
                decimal: true, signed: true),
            inputFormatters: formatoImporto,
            onChanged: (_) => setState(() {}),
            decoration:
                const InputDecoration(hintText: '0,00', suffixText: '€'),
          ),
          const SizedBox(height: 6),
          Text(
            _investimento
                ? 'Quanto hai messo nell\'investimento. I trasferimenti che '
                    'registri verso questo conto si sommano da soli.'
                : _modifica
                    ? 'Quanto c\'è oggi sul conto, come lo vedi nell\'app della '
                        'banca. I movimenti già registrati sono compresi.'
                    : 'Quanto c\'è adesso sul conto: i movimenti che registrerai '
                        'partiranno da qui.',
            style: TextStyle(fontSize: 12, color: p.ink3, height: 1.4),
          ),
        ],
        if (_investimento) ...[
          const SizedBox(height: 16),
          const SavyFieldLabel('Valore di oggi'),
          TextField(
            controller: _valore,
            keyboardType: const TextInputType.numberWithOptions(
                decimal: true, signed: true),
            inputFormatters: formatoImporto,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              hintText: 'Come lo vedi nell\'app del broker',
              suffixText: '€',
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Aggiornalo quando vuoi: la differenza con il versato è il '
            'rendimento, e il patrimonio conta questo valore. I versamenti '
            'dei giorni seguenti si sommano da soli. Vuoto, il conto vale '
            'quanto hai versato.'
            '${data == null ? '' : ' Ultimo aggiornamento: ${Fmt.dayMonth(data)} ${data.year}.'}',
            style: TextStyle(fontSize: 12, color: p.ink3, height: 1.4),
          ),
        ],
        const SizedBox(height: 16),
        const SavyFieldLabel('Colore'),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final c in AppColors.categoryColors)
              Semantics(
                button: true,
                selected: c == _colore,
                label: 'Colore ${Fmt.hex(c)}',
                child: GestureDetector(
                  onTap: () => setState(() => _colore = c),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: c,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: c.toARGB32() == _colore.toARGB32()
                            ? p.ink
                            : p.stroke,
                        width: c.toARGB32() == _colore.toARGB32() ? 3 : 1,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
        if (_errore != null) ...[
          const SizedBox(height: 14),
          Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
        ],
        const SizedBox(height: 22),
        SavyPrimaryButton(
          label: _modifica ? 'Salva modifiche' : 'Salva conto',
          loading: _inCorso,
          onPressed: _salva,
        ),
        if (_modifica) ...[
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: _inCorso ? null : _archivia,
                  style: TextButton.styleFrom(foregroundColor: p.ink2),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('Archivia'),
                ),
              ),
              Expanded(
                child: TextButton.icon(
                  onPressed:
                      _inCorso || !widget.conto!.canBeDeleted ? null : _elimina,
                  style: TextButton.styleFrom(foregroundColor: p.negative),
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  label: const Text('Elimina'),
                ),
              ),
            ],
          ),
          if (!widget.conto!.canBeDeleted)
            Text(
              'Un conto con dei movimenti non si elimina: si archivia.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.ink3),
            ),
        ],
        SizedBox(
            height: math.max(0, MediaQuery.viewInsetsOf(context).bottom - 200)),
      ],
    );
  }
}

/// Il saldo che arriva dalla banca, al posto del campo da compilare.
///
/// Se i movimenti in Savy non tornano, lo dice con la cifra e con la causa
/// più probabile; l'allineamento c'è, ma dopo la spiegazione, perché
/// allineare un doppione lo nasconde invece di toglierlo.
class _SaldoDallaBanca extends StatelessWidget {
  final Account conto;
  final VoidCallback? onAllinea;

  const _SaldoDallaBanca({required this.conto, required this.onAllinea});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final scarto = conto.bankGap;
    final letto = conto.bankBalanceAt;

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.chip,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_outlined, size: 18, color: p.ink2),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Il saldo arriva dalla banca',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            '${Fmt.euro(conto.bankBalance ?? 0)} secondo la banca'
            '${letto == null ? '' : ', letto ${_quando(letto)}'}. Le spese '
            'che segni a mano si vedono subito; quando la banca le '
            'contabilizza, le riconosce invece di aggiungerle di nuovo.',
            style: TextStyle(fontSize: 12.5, height: 1.45, color: p.ink2),
          ),
          if (scarto != 0) ...[
            const SizedBox(height: 12),
            Text(
              'I movimenti in Savy danno ${Fmt.euro(conto.bookBalance)}: '
              '${Fmt.euro(scarto.abs())} ${scarto < 0 ? 'in meno' : 'in più'} '
              'della banca. Di solito è un movimento registrato due volte, '
              'o uno che la banca ha e Savy no: i report lo contano. Se '
              'invece è sbagliato il saldo di partenza, allinealo.',
              style: TextStyle(fontSize: 12.5, height: 1.45, color: p.warn),
            ),
            const SizedBox(height: 10),
            SavyPillButton(
              label: 'Allinea il saldo di partenza',
              onTap: onAllinea ?? () {},
            ),
          ],
        ],
      ),
    );
  }
}
