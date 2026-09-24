import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/providers/app_providers.dart';
import '../../../../core/providers/bank_provider.dart';
import '../../../../core/services/bank_settings_service.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

const _pannello = 'https://enablebanking.com/cp/applications';
const _coloreBanca = Color(0xFF176DA7);

/// Collegamento diretto alla banca con Enable Banking.
///
/// Savy non ha un contratto con Enable Banking: ogni utente registra la
/// propria applicazione, gratuita per uso personale, e ne carica qui ID e
/// chiave. La schermata ripete l'essenziale della guida e verifica subito il
/// risultato, così un passaggio saltato si scopre adesso, con l'azione da
/// fare, e non a metà di un'autorizzazione.
class BankScreen extends ConsumerWidget {
  const BankScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banca = ref.watch(bankSettingsProvider);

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
            SavyTopBar(
              title: 'Collegamento banca',
              fallbackRoute: '/settings',
              // La guida sta qui e non dentro la pagina perché serve in
              // entrambi gli stati: a chi deve ancora configurare e a chi
              // ha già collegato e si trova davanti un caso nuovo.
              action: SavyCircleButton(
                icon: Icons.help_outline_rounded,
                tooltip: 'Guida al collegamento',
                onTap: () => context.push('/settings/bank/guida'),
              ),
            ),
            banca.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child:
                    Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
              ),
              error: (errore, traccia) => const _Configurazione(),
              data: (s) => s.isUsable
                  ? _Collegata(settings: s)
                  : const _Configurazione(),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// PRIMA CONFIGURAZIONE
// =============================================================================

class _Configurazione extends ConsumerStatefulWidget {
  const _Configurazione();

  @override
  ConsumerState<_Configurazione> createState() => _ConfigurazioneState();
}

class _ConfigurazioneState extends ConsumerState<_Configurazione> {
  final _id = TextEditingController();
  String? _pem;
  String? _nomeFile;
  bool _verifica = false;
  String? _errore;
  List<String> _problemi = const [];

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  Future<void> _scegliChiave() async {
    final risultato = await FilePicker.pickFiles(
      type: FileType.any,
      withData: true,
    );
    final file = risultato?.files.firstOrNull;
    if (file == null) return;

    final byte = file.bytes;
    final testo = byte == null ? '' : utf8.decode(byte, allowMalformed: true);
    if (!testo.contains('PRIVATE KEY')) {
      setState(() {
        _pem = null;
        _nomeFile = null;
        _errore = 'Questo file non è la chiave. Serve il file .pem che il '
            'browser ha scaricato quando hai registrato l\'applicazione: ha '
            'per nome l\'ID dell\'applicazione.';
      });
      return;
    }

    // Il browser dà al file il nome dell'ID dell'applicazione: se il campo
    // è ancora vuoto lo si compila, ed è un errore di battitura in meno.
    final base =
        file.name.replaceAll(RegExp(r'\.pem$', caseSensitive: false), '');
    setState(() {
      _pem = testo;
      _nomeFile = file.name;
      _errore = null;
      if (_id.text.trim().isEmpty &&
          RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(base)) {
        _id.text = base;
      }
    });
  }

  Future<void> _verificaESalva() async {
    final id = _id.text.trim();
    final pem = _pem;
    if (id.isEmpty || pem == null) {
      setState(() => _errore =
          'Servono sia l\'ID dell\'applicazione sia il file della chiave.');
      return;
    }

    setState(() {
      _verifica = true;
      _errore = null;
      _problemi = const [];
    });
    try {
      final esito = await ref
          .read(apiClientProvider)
          .verifyBankApp(appId: id, privateKey: pem);
      if (!mounted) return;
      if (esito['ok'] == true) {
        await ref.read(bankSettingsProvider.notifier).save(
              BankSettings(
                appId: id,
                privateKey: pem,
                appName: esito['name'] as String?,
              ),
            );
        if (mounted) {
          savySnack(context,
              'Applicazione verificata e salvata su questo dispositivo');
        }
      } else {
        setState(() => _problemi =
            ((esito['problems'] as List?) ?? const []).cast<String>());
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errore = savyErrorMessage(
            e, 'Non riesco a contattare il server di Savy. Riprova.'));
      }
    } finally {
      if (mounted) setState(() => _verifica = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final ritorno = ref.watch(bankRedirectUrlProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Savy può leggere i movimenti direttamente dalla tua banca, senza '
          'file da caricare. Passa da Enable Banking, un servizio autorizzato '
          'secondo la normativa europea sui pagamenti (PSD2), gratuito per '
          'uso personale. Serve una registrazione da fare una volta sola: '
          'circa un quarto d\'ora.',
          style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
        ),
        const SizedBox(height: 16),
        const _Nota(
          icona: Icons.lock_outline_rounded,
          colore: _coloreBanca,
          testo: 'L\'ID e la chiave restano su questo dispositivo: il server '
              'di Savy li usa solo per la richiesta in corso e non li salva. '
              'Savy può solo leggere i movimenti, non disporre pagamenti.',
        ),
        const SizedBox(height: 22),
        Text(
          'In breve',
          style: TextStyle(
              fontSize: 15, fontWeight: FontWeight.w700, color: p.ink),
        ),
        const SizedBox(height: 10),
        const _Passo(
            n: 1,
            testo: 'Registrati su enablebanking.com e apri «Applications».'),
        const _Passo(
          n: 2,
          testo: 'Registra una nuova applicazione in «Production». Fra gli '
              '«Allowed redirect URLs» incolla l\'indirizzo qui sotto.',
        ),
        const _Passo(
          n: 3,
          testo: 'Il browser scarica un file .pem: è la chiave, tienilo.',
        ),
        const _Passo(
          n: 4,
          testo: 'Premi «Link accounts» («Activate by linking accounts» la '
              'prima volta) e collega ogni conto che vuoi in Savy.',
        ),
        const _Passo(
          n: 5,
          testo: 'Torna qui: inserisci l\'ID dell\'applicazione e carica il '
              'file .pem.',
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: SavyLink(
            label: 'Guida completa, con i casi particolari',
            onTap: () => context.push('/settings/bank/guida'),
          ),
        ),
        const SizedBox(height: 12),
        SavyCard(
          padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Indirizzo di ritorno',
                      style: TextStyle(fontSize: 12, color: p.ink3),
                    ),
                    const SizedBox(height: 3),
                    SelectableText(
                      ritorno.valueOrNull ?? '…',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Copia',
                icon: Icon(Icons.copy_rounded, color: p.ink2, size: 20),
                onPressed: ritorno.valueOrNull == null
                    ? null
                    : () {
                        Clipboard.setData(
                            ClipboardData(text: ritorno.valueOrNull!));
                        savySnack(context, 'Indirizzo copiato');
                      },
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => launchUrl(
              Uri.parse(_pannello),
              mode: LaunchMode.externalApplication,
            ),
            icon: const Icon(Icons.open_in_new_rounded, size: 16),
            label: const Text('Apri il pannello di Enable Banking'),
          ),
        ),
        const SizedBox(height: 18),
        const SavyFieldLabel('ID dell\'applicazione'),
        TextField(
          controller: _id,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            hintText: 'aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee',
            suffixIcon: IconButton(
              tooltip: 'Incolla',
              icon: const Icon(Icons.content_paste_rounded),
              onPressed: () async {
                final dati = await Clipboard.getData(Clipboard.kTextPlain);
                final testo = dati?.text?.trim();
                if (testo != null && testo.isNotEmpty) _id.text = testo;
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        const SavyFieldLabel('Chiave privata'),
        SavyDashedButton(
          title: _nomeFile ?? 'Scegli il file .pem',
          subtitle: _pem == null
              ? 'Il file scaricato quando hai registrato l\'applicazione'
              : 'Caricato · tocca per cambiarlo',
          onTap: _scegliChiave,
        ),
        for (final problema in _problemi) ...[
          const SizedBox(height: 12),
          _Nota(
            icona: Icons.error_outline_rounded,
            colore: p.negative,
            testo: problema,
          ),
        ],
        if (_errore != null) ...[
          const SizedBox(height: 12),
          Text(_errore!, style: TextStyle(fontSize: 13, color: p.negative)),
        ],
        const SizedBox(height: 20),
        SavyPrimaryButton(
          label: 'Verifica e salva',
          loading: _verifica,
          onPressed: _verifica ? null : _verificaESalva,
        ),
      ],
    );
  }
}

// =============================================================================
// APPLICAZIONE CONFIGURATA
// =============================================================================

class _Collegata extends ConsumerStatefulWidget {
  final BankSettings settings;

  const _Collegata({required this.settings});

  @override
  ConsumerState<_Collegata> createState() => _CollegataState();
}

class _CollegataState extends ConsumerState<_Collegata> {
  bool _sincronizzo = false;
  bool _collego = false;
  Map<String, dynamic>? _esito;

  /// Il conto della banca di cui si sta leggendo il saldo. La banca può
  /// metterci decine di secondi: senza un segno, il tocco sembrava non
  /// fare niente, e toccare di nuovo mandava altre letture.
  String? _riallineo;

  @override
  void initState() {
    super.initState();
    // Un'autorizzazione lasciata a metà: l'app è stata chiusa mentre
    // l'utente era nella pagina della banca.
    WidgetsBinding.instance.addPostFrameCallback((_) => _riprendiAttesa());
  }

  Future<void> _riprendiAttesa() async {
    final attesa = await BankPendingStore.load();
    if (attesa == null || !mounted) return;
    await _attendi(attesa);
  }

  Future<void> _collega([String? banca]) async {
    final scelta = banca ??
        await showSavySheet<String>(
          context,
          builder: (_) => const _SceltaBanca(),
          scrollable: false,
        );
    if (scelta == null || !mounted) return;

    setState(() => _collego = true);
    try {
      final avvio =
          await ref.read(apiClientProvider).startBankAuth(aspspName: scelta);
      final attesa = BankPending(
        state: avvio['state'] as String,
        bank: scelta,
        url: avvio['url'] as String,
        startedAt: DateTime.now(),
      );
      await BankPendingStore.save(attesa);
      if (!mounted) return;
      await _attendi(attesa);
    } catch (e) {
      if (mounted) {
        savySnack(
          context,
          savyErrorMessage(
              e, 'Non riesco ad avviare il collegamento. Riprova.'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _collego = false);
    }
  }

  Future<void> _attendi(BankPending attesa) async {
    final collegamento = await showSavySheet<Map<String, dynamic>>(
      context,
      builder: (_) => _AttesaBanca(attesa: attesa),
    );
    if (!mounted || collegamento == null) return;
    ref.invalidate(bankConnectionsProvider);
    final conti = (collegamento['accounts'] as List?)?.length ?? 0;
    savySnack(
      context,
      conti == 1
          ? '${attesa.bank} collegata: scegli in quale conto di Savy mettere i movimenti'
          : '${attesa.bank} collegata con $conti conti: abbinali ai conti di Savy',
    );
  }

  Future<void> _abbina(String linkId, String? accountId) async {
    try {
      await ref.read(apiClientProvider).updateBankLink(linkId, accountId);
      ref.invalidate(bankConnectionsProvider);
      ref.read(accountsProvider.notifier).refresh();
    } catch (e) {
      if (mounted) {
        savySnack(context, savyErrorMessage(e), error: true);
      }
    }
  }

  Future<void> _usaSaldo(String linkId, bool usa) async {
    try {
      await ref.read(apiClientProvider).setBankLinkBalance(linkId, usa);
      ref.invalidate(bankConnectionsProvider);
      // Il saldo mostrato del conto cambia subito: acceso aspetta il
      // prossimo aggiornamento, spento torna a quello dei movimenti.
      ref.read(accountsProvider.notifier).refresh();
    } catch (e) {
      if (mounted) {
        savySnack(context, savyErrorMessage(e), error: true);
      }
    }
  }

  Future<void> _riallinea(String linkId) async {
    if (_riallineo != null) return;
    setState(() => _riallineo = linkId);
    final Map<String, dynamic> esito;
    try {
      esito = await ref.read(apiClientProvider).alignBankBalance(linkId);
    } catch (e) {
      if (mounted) setState(() => _riallineo = null);
      if (mounted) {
        savySnack(
            context,
            savyErrorMessage(
                e,
                'Non riesco a leggere il saldo. '
                'Riprova.'),
            error: true);
      }
      return;
    }
    if (esito['aligned'] == true) {
      ref.read(accountsProvider.notifier).refresh();
    }
    if (!mounted) return;
    setState(() => _riallineo = null);
    await showSavySheet<void>(
      context,
      builder: (_) => _EsitoRiallineamento(esito: esito),
    );
  }

  Future<void> _scollega(Map<String, dynamic> connessione) async {
    final nome = connessione['aspsp_name'] as String? ?? 'questa banca';
    final ok = await savyConfirm(
      context,
      title: 'Scollegare $nome?',
      message: 'Savy smette di leggere i movimenti da questa banca. Quelli '
          'già importati restano dove sono.',
      confirmLabel: 'Scollega',
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref
          .read(apiClientProvider)
          .deleteBankConnection(connessione['id'] as String);
      ref.invalidate(bankConnectionsProvider);
    } catch (e) {
      if (mounted) savySnack(context, savyErrorMessage(e), error: true);
    }
  }

  Future<void> _sincronizza() async {
    setState(() {
      _sincronizzo = true;
      _esito = null;
    });
    try {
      final esito = await ref.read(apiClientProvider).syncBank(manual: true);
      if (!mounted) return;
      aggiornaDopoBanca(ref);
      setState(() => _esito = esito);
    } catch (e) {
      if (mounted) {
        savySnack(
          context,
          savyErrorMessage(e, 'Aggiornamento non riuscito. Riprova.'),
          error: true,
        );
      }
    } finally {
      if (mounted) setState(() => _sincronizzo = false);
    }
  }

  Future<void> _rimuovi() async {
    final ok = await savyConfirm(
      context,
      title: 'Rimuovere l\'applicazione da questo dispositivo?',
      message: 'Da qui Savy non potrà più leggere i movimenti finché non la '
          'carichi di nuovo. I movimenti già importati restano.',
      confirmLabel: 'Rimuovi',
      destructive: true,
    );
    if (!ok) return;
    await ref.read(bankSettingsProvider.notifier).clear();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final connessioni = ref.watch(bankConnectionsProvider);
    final conti = ref.watch(activeAccountsProvider);
    final id = widget.settings.appId ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SavyCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const SavyIconTile(
                icon: Icons.verified_user_outlined,
                color: _coloreBanca,
                size: 40,
                radius: 13,
                iconSize: 20,
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.settings.appName ?? 'Applicazione Enable Banking',
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'ID ${id.length > 8 ? '${id.substring(0, 8)}…' : id}'
                      ' · salvata su questo dispositivo',
                      style: TextStyle(fontSize: 12.5, color: p.ink3),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        connessioni.when(
          loading: () => const Padding(
            padding: EdgeInsets.symmetric(vertical: 30),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2.5)),
          ),
          error: (errore, traccia) => SavyEmptyState(
            icon: Icons.cloud_off_rounded,
            title: 'Non riesco a caricare i collegamenti',
            message: savyErrorMessage(errore, 'Controlla la connessione.'),
            action: SavyPillButton(
              label: 'Riprova',
              onTap: () => ref.invalidate(bankConnectionsProvider),
            ),
          ),
          data: (elenco) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (elenco.isEmpty)
                const SavyEmptyState(
                  icon: Icons.link_rounded,
                  title: 'Nessuna banca collegata',
                  message: 'Collega la banca che hai già attivato nel '
                      'pannello di Enable Banking.',
                ),
              for (final c in elenco)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _CardConnessione(
                    connessione: c,
                    conti: [
                      for (final a in conti) (a.id, a.name, a.displayColor)
                    ],
                    onAbbina: _abbina,
                    onUsaSaldo: _usaSaldo,
                    onRiallinea: _riallinea,
                    riallineo: _riallineo,
                    onRinnova: () => _collega(c['aspsp_name'] as String?),
                    onScollega: () => _scollega(c),
                  ),
                ),
              const SizedBox(height: 4),
              SavyDashedButton(
                title: _collego ? 'Un momento…' : 'Collega una banca',
                subtitle: 'Scegli la banca ed entra come fai di solito',
                onTap: _collego ? () {} : () => _collega(),
              ),
              // È la domanda che arriva subito dopo il primo collegamento:
              // sta qui, accanto al pulsante che si sta per premere una
              // seconda volta, e non in fondo alla pagina.
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Center(
                  child: SavyLink(
                    label: 'Ho due conti da collegare, come faccio?',
                    fontSize: 13.5,
                    onTap: () =>
                        context.push('/settings/bank/guida?sezione=due-conti'),
                  ),
                ),
              ),
              if (elenco.any((c) => (c['accounts'] as List? ?? const [])
                  .any((a) => a['account_id'] != null))) ...[
                const SizedBox(height: 18),
                SavyPrimaryButton(
                  label: 'Aggiorna i movimenti ora',
                  loading: _sincronizzo,
                  onPressed: _sincronizzo ? null : _sincronizza,
                ),
              ],
            ],
          ),
        ),
        if (_esito != null) ...[
          const SizedBox(height: 16),
          _Esito(esito: _esito!),
        ],
        const SizedBox(height: 20),
        _Nota(
          icona: Icons.schedule_rounded,
          colore: p.ink3,
          testo: 'Savy scarica i movimenti nuovi da solo quando apri l\'app, '
              'al massimo ogni sei ore: senza di te davanti, le banche '
              'permettono poche letture al giorno. Il consenso dura fino a '
              '180 giorni; quando sta per scadere lo vedi qui e lo rinnovi '
              'in un minuto.',
        ),
        const SizedBox(height: 14),
        Center(
          child: SavyLink(
            label: 'Rimuovi l\'applicazione da questo dispositivo',
            color: AppColors.negative,
            fontSize: 14,
            onTap: _rimuovi,
          ),
        ),
      ],
    );
  }
}

class _CardConnessione extends StatelessWidget {
  final Map<String, dynamic> connessione;

  /// id, nome e colore dei conti di Savy.
  final List<(String, String, Color)> conti;
  final Future<void> Function(String linkId, String? accountId) onAbbina;
  final Future<void> Function(String linkId, bool usa) onUsaSaldo;
  final Future<void> Function(String linkId) onRiallinea;

  /// Il conto della banca di cui si sta leggendo il saldo, se c'è.
  final String? riallineo;
  final VoidCallback onRinnova;
  final VoidCallback onScollega;

  const _CardConnessione({
    required this.connessione,
    required this.conti,
    required this.onAbbina,
    required this.onUsaSaldo,
    required this.onRiallinea,
    this.riallineo,
    required this.onRinnova,
    required this.onScollega,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final nome = connessione['aspsp_name'] as String? ?? 'Banca';
    final scaduto = connessione['expired'] == true;
    final giorni = (connessione['days_left'] as num?)?.toInt() ?? 0;
    final ultimo =
        DateTime.tryParse(connessione['last_synced_at'] as String? ?? '');
    final contiBanca = ((connessione['accounts'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();

    final String stato;
    final Color coloreStato;
    if (scaduto) {
      stato = 'Consenso scaduto: rinnovalo per riprendere';
      coloreStato = p.negative;
    } else {
      stato = 'Consenso valido ancora $giorni giorni'
          '${ultimo != null ? ' · aggiornato ${_quando(ultimo.toLocal())}' : ''}';
      coloreStato = giorni <= 14 ? p.warn : p.ink3;
    }

    return SavyCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              SavyIconTile(
                text: nome.isEmpty ? 'B' : nome[0].toUpperCase(),
                color: _coloreBanca,
                size: 40,
                radius: 13,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      nome,
                      style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(stato,
                        style: TextStyle(fontSize: 12.5, color: coloreStato)),
                  ],
                ),
              ),
            ],
          ),
          for (final conto in contiBanca) ...[
            const SizedBox(height: 14),
            Divider(height: 1, color: p.stroke),
            const SizedBox(height: 12),
            Text(
              [
                conto['name'] as String? ?? 'Conto',
                if (conto['iban'] != null) conto['iban'] as String,
              ].join(' · '),
              style: TextStyle(
                  fontSize: 14, fontWeight: FontWeight.w600, color: p.ink),
            ),
            const SizedBox(height: 4),
            Text(
              conto['account_id'] == null
                  ? 'Scegli dove mettere i movimenti:'
                  : 'I movimenti finiscono in:',
              style: TextStyle(fontSize: 12.5, color: p.ink3),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (id, nomeConto, colore) in conti)
                  SavyChoiceChip(
                    label: nomeConto,
                    swatch: colore,
                    selected: conto['account_id'] == id,
                    onTap: () => onAbbina(conto['id'] as String, id),
                  ),
                SavyChoiceChip(
                  label: 'Non importare',
                  selected: conto['account_id'] == null,
                  onTap: () => onAbbina(conto['id'] as String, null),
                ),
              ],
            ),
            if (conto['account_id'] != null) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Saldo dalla banca',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          // Spegnerlo serve quando la banca dà un numero che
                          // non è il saldo: certe carte di credito riportano
                          // il debito col segno rovesciato.
                          conto['use_balance'] != false
                              ? 'Il conto in Savy ha lo stesso saldo della '
                                  'banca, qualunque cosa succeda ai movimenti.'
                              : 'Il saldo in Savy è la somma dei movimenti. '
                                  'Accendilo se non torna con la banca.',
                          style: TextStyle(
                              fontSize: 12, height: 1.4, color: p.ink3),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  SavyToggle(
                    value: conto['use_balance'] != false,
                    onChanged: (v) => onUsaSaldo(conto['id'] as String, v),
                  ),
                ],
              ),
              if (!scaduto) ...[
                const SizedBox(height: 8),
                // Il saldo si rilegge da solo al massimo due volte al
                // giorno: questo lo rilegge adesso, e se non può dice
                // perché, invece di lasciare due numeri diversi senza
                // spiegazione.
                if (riallineo == conto['id'])
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                    child: Row(
                      children: [
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Chiedo il saldo alla banca, può volerci '
                            'qualche secondo…',
                            style: TextStyle(fontSize: 13, color: p.ink3),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  SavyLink(
                    label: 'Riallinea il saldo',
                    color: riallineo != null ? p.ink3 : null,
                    onTap: riallineo != null
                        ? null
                        : () => onRiallinea(conto['id'] as String),
                  ),
              ],
            ],
          ],
          const SizedBox(height: 14),
          Row(
            children: [
              if (scaduto || giorni <= 30)
                SavyLink(label: 'Rinnova il consenso', onTap: onRinnova),
              const Spacer(),
              SavyLink(
                label: 'Scollega',
                color: p.negative,
                onTap: onScollega,
              ),
            ],
          ),
          if (conti.isEmpty) ...[
            const SizedBox(height: 8),
            SavyLink(
              label: 'Crea un conto in Savy',
              onTap: () => context.push('/accounts?nuovo=1'),
            ),
          ],
        ],
      ),
    );
  }

  static String _quando(DateTime d) {
    String due(int n) => n.toString().padLeft(2, '0');
    return '${due(d.day)}/${due(d.month)} alle ${due(d.hour)}:${due(d.minute)}';
  }
}

class _Esito extends StatelessWidget {
  final Map<String, dynamic> esito;

  const _Esito({required this.esito});

  static String _periodo(Map<String, dynamic> c) {
    String data(Object? iso) {
      final d = DateTime.tryParse(iso?.toString() ?? '');
      if (d == null) return '?';
      String due(int n) => n.toString().padLeft(2, '0');
      return '${due(d.day)}/${due(d.month)}/${d.year}';
    }

    final nome = [c['bank'], c['name']].whereType<String>().join(' · ');
    final ricevuti = (c['received'] as num?)?.toInt() ?? 0;
    final attesa = (c['pending'] as num?)?.toInt() ?? 0;
    final ripetuti = (c['repeated'] as num?)?.toInt() ?? 0;
    final saldo = c['bank_balance'] as num?;
    return [
      if (ricevuti == 0)
        '$nome: la banca non ha mandato movimenti dal '
            '${data(c['requested_from'])}.'
      else
        '$nome: la banca ha mandato $ricevuti movimenti, dal '
            '${data(c['first_date'])} al ${data(c['last_date'])} (chiesti '
            'dal ${data(c['requested_from'])}).',
      if (attesa > 0)
        '$attesa ancora da contabilizzare: arriveranno quando la banca li '
            'conferma.',
      if (ripetuti > 0) '$ripetuti ripetuti dalla banca, contati una volta.',
      if (saldo != null)
        'Saldo contabile secondo la banca: ${Fmt.euro(saldo.toDouble())}.',
    ].join(' ');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final importati = (esito['imported'] as num?)?.toInt() ?? 0;
    final doppi = (esito['skipped_duplicates'] as num?)?.toInt() ?? 0;
    final daRivedere = (esito['needs_review'] as num?)?.toInt() ?? 0;
    final riconosciuti = (esito['matched_manual'] as num?)?.toInt() ?? 0;
    final scaduti = ((esito['expired'] as List?) ?? const []).cast<String>();
    final errori = ((esito['errors'] as List?) ?? const []).cast<String>();
    final conti = ((esito['accounts'] as List?) ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();

    Widget riga(String etichetta, int n, Color colore) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Expanded(
                child: Text(etichetta,
                    style: TextStyle(fontSize: 14.5, color: p.ink)),
              ),
              Text(
                '$n',
                style: TextStyle(
                  fontSize: 17,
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
        SavyCard(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          child: Column(
            children: [
              riga('Movimenti nuovi', importati, p.positive),
              Divider(height: 1, color: p.stroke),
              riga('Già presenti, saltati', doppi, p.ink3),
              Divider(height: 1, color: p.stroke),
              riga('Da categorizzare', daRivedere, p.warn),
              // Prima entravano una seconda volta, e il saldo scendeva di
              // spese che nessuno aveva fatto due volte.
              if (riconosciuti > 0) ...[
                Divider(height: 1, color: p.stroke),
                riga('Già scritti a mano, riconosciuti', riconosciuti,
                    p.positive),
              ],
            ],
          ),
        ),
        if (importati > 0) ...[
          const SizedBox(height: 10),
          Align(
            alignment: Alignment.centerLeft,
            child: SavyPillButton(
              label: 'Vedi i movimenti arrivati',
              onTap: () => context.go(kRottaArrivatiDiRecente),
            ),
          ),
        ],
        // Cosa ha mandato la banca per ogni conto: dice se i 90 giorni sono
        // arrivati davvero, o se la banca ne concede meno.
        for (final conto in conti) ...[
          const SizedBox(height: 10),
          _Nota(
            icona: Icons.account_balance_outlined,
            colore: _coloreBanca,
            testo: _periodo(conto),
          ),
        ],
        for (final banca in scaduti) ...[
          const SizedBox(height: 10),
          _Nota(
            icona: Icons.event_busy_rounded,
            colore: p.warn,
            testo: 'Il consenso di $banca è scaduto: rinnovalo per '
                'ricevere i movimenti nuovi.',
          ),
        ],
        for (final errore in errori) ...[
          const SizedBox(height: 10),
          _Nota(
            icona: Icons.error_outline_rounded,
            colore: p.negative,
            testo: errore,
          ),
        ],
      ],
    );
  }
}

// =============================================================================
// SCELTA DELLA BANCA E ATTESA DEL CONSENSO
// =============================================================================

class _SceltaBanca extends ConsumerStatefulWidget {
  const _SceltaBanca();

  @override
  ConsumerState<_SceltaBanca> createState() => _SceltaBancaState();
}

class _SceltaBancaState extends ConsumerState<_SceltaBanca> {
  String _filtro = '';

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final banche = ref.watch(bankAspspsProvider);

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.75,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Quale banca?',
            style: TextStyle(
                fontSize: 20, fontWeight: FontWeight.w700, color: p.ink),
          ),
          const SizedBox(height: 12),
          TextField(
            autofocus: false,
            decoration: const InputDecoration(
              hintText: 'Cerca',
              prefixIcon: Icon(Icons.search_rounded),
            ),
            onChanged: (v) => setState(() => _filtro = v.trim().toLowerCase()),
          ),
          const SizedBox(height: 10),
          Expanded(
            child: banche.when(
              loading: () => const Center(
                  child: CircularProgressIndicator(strokeWidth: 2.5)),
              error: (errore, traccia) => Center(
                child: Text(
                  savyErrorMessage(
                      errore, 'Non riesco a caricare l\'elenco delle banche.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: p.negative),
                ),
              ),
              data: (elenco) {
                final visibili = elenco
                    .where((b) => (b['name'] as String? ?? '')
                        .toLowerCase()
                        .contains(_filtro))
                    .toList();
                if (visibili.isEmpty) {
                  return Center(
                    child: Text('Nessuna banca con questo nome',
                        style: TextStyle(color: p.ink3)),
                  );
                }
                return ListView.separated(
                  itemCount: visibili.length,
                  separatorBuilder: (_, i) =>
                      Divider(height: 1, color: p.stroke),
                  itemBuilder: (context, i) {
                    final nome = visibili[i]['name'] as String;
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(nome, style: TextStyle(color: p.ink)),
                      trailing:
                          Icon(Icons.chevron_right_rounded, color: p.ink3),
                      onTap: () => Navigator.pop(context, nome),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Aspetta che la banca rimandi indietro l'utente, poi completa il
/// collegamento.
///
/// La pagina della banca si apre da un pulsante di questo foglio e non
/// subito dopo la richiesta al server: Safari blocca le finestre che non
/// nascono da un tocco, e sulla PWA il collegamento non partirebbe.
class _AttesaBanca extends ConsumerStatefulWidget {
  final BankPending attesa;

  const _AttesaBanca({required this.attesa});

  @override
  ConsumerState<_AttesaBanca> createState() => _AttesaBancaState();
}

class _AttesaBancaState extends ConsumerState<_AttesaBanca>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _controllo = false;
  bool _aperta = false;
  bool _suggerimento = false;
  String? _errore;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _controlla());
    _controlla();
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState stato) {
    if (stato == AppLifecycleState.resumed) _controlla();
  }

  Future<void> _apriBanca() async {
    setState(() => _aperta = true);
    await launchUrl(
      Uri.parse(widget.attesa.url),
      mode: LaunchMode.externalApplication,
    );
  }

  /// Chiede al server a che punto è l'autorizzazione e, se la banca ha dato
  /// il consenso, completa il collegamento. Restituisce lo stato letto.
  Future<String?> _controlla() async {
    if (_controllo || _errore != null) return null;
    _controllo = true;
    final api = ref.read(apiClientProvider);
    try {
      final stato = await api.getBankAuthStatus(widget.attesa.state);
      if (!mounted) return null;
      final valore = stato['status'] as String?;
      switch (valore) {
        // «connected»: già completato da una richiesta precedente, per
        // esempio prima che il sistema chiudesse l'app. Il server restituisce
        // lo stesso collegamento.
        case 'authorized' || 'connected':
          _timer?.cancel();
          final collegamento =
              await api.completeBankConnection(widget.attesa.state);
          await BankPendingStore.clear();
          if (mounted) Navigator.pop(context, collegamento);
        case 'error':
          _timer?.cancel();
          await BankPendingStore.clear();
          if (mounted) {
            setState(() => _errore = stato['message'] as String? ??
                'La banca non ha dato il consenso.');
          }
      }
      return valore;
    } catch (e) {
      // Un errore di rete durante l'attesa non chiude il foglio: si
      // riprova al giro successivo. Un 4xx invece è definitivo.
      final definitivo = savyErrorMessage(e, '') != '';
      if (definitivo && mounted) {
        _timer?.cancel();
        await BankPendingStore.clear();
        if (mounted) setState(() => _errore = savyErrorMessage(e));
      }
      return null;
    } finally {
      _controllo = false;
    }
  }

  Future<void> _hoFinito() async {
    final stato = await _controlla();
    if (mounted && stato == 'waiting') setState(() => _suggerimento = true);
  }

  Future<void> _annulla() async {
    await BankPendingStore.clear();
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final banca = widget.attesa.bank;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Accedi a $banca',
          style: TextStyle(
              fontSize: 20, fontWeight: FontWeight.w700, color: p.ink),
        ),
        const SizedBox(height: 12),
        if (_errore != null) ...[
          _Nota(
            icona: Icons.error_outline_rounded,
            colore: p.negative,
            testo: _errore!,
          ),
          const SizedBox(height: 18),
          SavyPrimaryButton(label: 'Chiudi', onPressed: _annulla),
        ] else ...[
          const _Passo(
            n: 1,
            testo: 'Apri la pagina della banca ed entra come fai di solito.',
          ),
          const _Passo(
            n: 2,
            testo: 'Autorizza la lettura dei conti. Se confermi nell\'app '
                'della banca, poi torna al browser.',
          ),
          const _Passo(
            n: 3,
            testo: 'Aspetta la pagina «Fatto, torna su Savy»: solo allora il '
                'consenso arriva a Savy. Poi rientra qui, il collegamento si '
                'completa da solo.',
          ),
          const SizedBox(height: 16),
          SavyPrimaryButton(
            label: _aperta
                ? 'Riapri la pagina della banca'
                : 'Apri la pagina della banca',
            onPressed: widget.attesa.url.isEmpty ? null : _apriBanca,
          ),
          if (_aperta) ...[
            const SizedBox(height: 8),
            Text(
              'Riaprila solo se l\'hai chiusa prima di finire: ogni volta la '
              'banca ricomincia da capo.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: p.ink3),
            ),
          ],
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
              Text('In attesa della banca…',
                  style: TextStyle(fontSize: 13.5, color: p.ink3)),
            ],
          ),
          if (_suggerimento) ...[
            const SizedBox(height: 12),
            _Nota(
              icona: Icons.info_outline_rounded,
              colore: p.warn,
              testo: 'La banca non ha ancora rimandato a Savy. Torna nella '
                  'scheda del browser: se è ferma su una pagina che si '
                  'carica, aspetta «Fatto, torna su Savy». Se il server di '
                  'Savy era inattivo può volerci fino a un minuto.',
            ),
          ],
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SavyLink(label: 'Ho finito', fontSize: 14, onTap: _hoFinito),
              const SizedBox(width: 28),
              SavyLink(
                label: 'Annulla',
                color: p.ink3,
                fontSize: 14,
                onTap: _annulla,
              ),
            ],
          ),
        ],
      ],
    );
  }
}

// =============================================================================
// ELEMENTI
// =============================================================================

class _Passo extends StatelessWidget {
  final int n;
  final String testo;

  const _Passo({required this.n, required this.testo});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _coloreBanca.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Text(
              '$n',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: _coloreBanca,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              testo,
              style: TextStyle(fontSize: 14, height: 1.4, color: p.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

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

/// Com'è andato il riallineamento: i numeri letti e, se serve, il perché.
class _EsitoRiallineamento extends StatelessWidget {
  final Map<String, dynamic> esito;

  const _EsitoRiallineamento({required this.esito});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final allineato = esito['aligned'] == true;
    final contabile = (esito['booked'] as num?)?.toDouble();
    final disponibile = (esito['available'] as num?)?.toDouble();
    final prima = (esito['savy_before'] as num?)?.toDouble();
    final dopo = (esito['savy_after'] as num?)?.toDouble();
    final motivo = esito['reason'] as String?;

    Widget riga(String etichetta, String valore) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            children: [
              Expanded(
                child: Text(etichetta,
                    style: TextStyle(fontSize: 14, color: p.ink2)),
              ),
              Text(
                valore,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SavySheetHeader(
          title: allineato ? 'Saldo riallineato' : 'Saldo non riallineato',
        ),
        if (contabile != null)
          riga('Saldo contabile della banca', Fmt.euro(contabile)),
        if (prima != null && dopo != null)
          riga(
            'Saldo di ${esito['account_name'] ?? 'Savy'}',
            allineato && prima != dopo
                ? '${Fmt.euro(prima)} → ${Fmt.euro(dopo)}'
                : Fmt.euro(dopo),
          ),
        if (motivo != null) ...[
          const SizedBox(height: 6),
          Text(motivo,
              style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2)),
        ],
        // La differenza che l'utente vede più spesso: l'app della banca
        // mette in evidenza il disponibile, che conta anche i pagamenti
        // non ancora contabilizzati.
        if (disponibile != null &&
            contabile != null &&
            (disponibile - contabile).abs() >= 0.01) ...[
          const SizedBox(height: 10),
          Text(
            'L\'app della banca può mostrare il saldo disponibile, '
            '${Fmt.euro(disponibile)}: comprende i pagamenti non ancora '
            'contabilizzati, e a volte il fido. Savy segue il contabile, e '
            'quei pagamenti entrano quando la banca li registra.',
            style: TextStyle(fontSize: 13, height: 1.45, color: p.ink3),
          ),
        ],
        const SizedBox(height: 18),
        SavyPrimaryButton(
          label: 'Ok',
          onPressed: () => Navigator.of(context).pop(),
        ),
      ],
    );
  }
}
