import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/providers/bank_provider.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/widgets/savy_widgets.dart';

const _pannello = 'https://enablebanking.com/cp/applications';
const _coloreBanca = Color(0xFF176DA7);

/// L'ancora a cui arrivare aprendo la guida da un punto preciso.
///
/// La schermata del collegamento ripete l'essenziale; qui c'è il resto,
/// e chi arriva da «Ho due conti, come faccio?» deve trovarsi davanti
/// quella risposta, non l'inizio di una pagina lunga.
enum SezioneGuida { inizio, dueConti, problemi }

SezioneGuida sezioneGuidaDa(String? nome) => switch (nome) {
      'due-conti' => SezioneGuida.dueConti,
      'problemi' => SezioneGuida.problemi,
      _ => SezioneGuida.inizio,
    };

/// La guida al collegamento con la banca.
///
/// Sta fuori dalla schermata del collegamento di proposito: lì servono i
/// cinque passi e i pulsanti, qui le cose che si scoprono dopo — due
/// conti da collegare, un consenso che scade, la banca che manda meno
/// movimenti del previsto — e che altrimenti finirebbero per gonfiare la
/// schermata da cui si lavora.
class BankGuideScreen extends ConsumerStatefulWidget {
  final SezioneGuida sezione;

  const BankGuideScreen({super.key, this.sezione = SezioneGuida.inizio});

  @override
  ConsumerState<BankGuideScreen> createState() => _BankGuideScreenState();
}

class _BankGuideScreenState extends ConsumerState<BankGuideScreen> {
  final _dueConti = GlobalKey();
  final _problemi = GlobalKey();

  @override
  void initState() {
    super.initState();
    if (widget.sezione != SezioneGuida.inizio) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _vaiAllaSezione());
    }
  }

  void _vaiAllaSezione() {
    final chiave = switch (widget.sezione) {
      SezioneGuida.dueConti => _dueConti,
      SezioneGuida.problemi => _problemi,
      SezioneGuida.inizio => null,
    };
    final contesto = chiave?.currentContext;
    if (contesto == null) return;
    Scrollable.ensureVisible(
      contesto,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOut,
      alignment: 0.05,
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final ritorno = ref.watch(bankRedirectUrlProvider).valueOrNull;

    return Scaffold(
      body: SavyBackground(
        washes: false,
        // Non una ListView: qui le sezioni servono tutte costruite, perché
        // «Ho due conti, come faccio?» arriva puntando a una sezione che
        // sta sotto la piega, e una lista pigra non la costruirebbe — così
        // non ci sarebbe niente a cui scorrere. La pagina è testo fermo,
        // quindi costruirla intera non costa niente.
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            kSavyGutter,
            MediaQuery.paddingOf(context).top,
            kSavyGutter,
            savyBottomSpace(context),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SavyTopBar(
                title: 'Guida al collegamento',
                fallbackRoute: '/settings/bank',
              ),
              Text(
                'Tutto quello che serve sapere per leggere i movimenti '
                'direttamente dalla banca: come si attiva, come si collegano '
                'due conti e cosa fare quando qualcosa non torna.',
                style: TextStyle(fontSize: 14, height: 1.5, color: p.ink2),
              ),

              // ---------------------------------------------------------------
              const SavySectionLabel('Come funziona'),
              const _Scheda(
                children: [
                  _Testo(
                    'Savy non ha un contratto con le banche. Passa da Enable '
                    'Banking, un servizio autorizzato secondo la normativa '
                    'europea sui pagamenti (PSD2), dove ogni utente registra '
                    'la propria applicazione: è gratuita per uso personale.',
                  ),
                  _Testo(
                    'L\'ID dell\'applicazione e la chiave privata restano su '
                    'questo dispositivo. Il server di Savy li riceve solo per '
                    'la richiesta in corso e non li salva né in database né '
                    'su disco: senza il tuo dispositivo, nessuno può leggere '
                    'i tuoi conti.',
                  ),
                  _Nota(
                    icona: Icons.lock_outline_rounded,
                    colore: _coloreBanca,
                    testo: 'Il permesso è di sola lettura. Savy può vedere i '
                        'movimenti e il saldo, non può disporre pagamenti né '
                        'spostare denaro.',
                  ),
                ],
              ),

              // ---------------------------------------------------------------
              const SavySectionLabel('Prima di cominciare'),
              _Scheda(
                children: [
                  const _Testo(
                    'Si fa una volta sola e richiede un quarto d\'ora scarso. '
                    'Serve un computer o un telefono con il browser, le '
                    'credenziali della banca e un\'email.',
                  ),
                  const _Passo(
                    n: 1,
                    testo: 'Registrati su enablebanking.com e apri '
                        '«Applications».',
                  ),
                  const _Passo(
                    n: 2,
                    testo: 'Registra una nuova applicazione scegliendo '
                        '«Production». La «Sandbox» usa banche finte: ci si '
                        'collega tutto senza errori e poi non arriva nessun '
                        'movimento vero.',
                  ),
                  const _Passo(
                    n: 3,
                    testo: 'Fra gli «Allowed redirect URLs» incolla '
                        'l\'indirizzo che trovi nella schermata del '
                        'collegamento, esattamente com\'è: un carattere di '
                        'differenza e la banca rifiuta il ritorno.',
                  ),
                  const _Passo(
                    n: 4,
                    testo: 'Il browser scarica un file .pem: è la chiave '
                        'privata e viene data una volta sola. Tienila da '
                        'parte; se la perdi, si registra un\'altra '
                        'applicazione.',
                  ),
                  const _Passo(
                    n: 5,
                    testo: 'Nella scheda dell\'applicazione premi «Link '
                        'accounts» («Activate by linking accounts» finché non '
                        'è attiva) e collega il tuo conto entrando nella '
                        'banca. L\'applicazione vede solo i conti elencati '
                        'lì, sotto «Linked accounts».',
                  ),
                  const _Passo(
                    n: 6,
                    testo: 'Torna in Savy, inserisci l\'ID dell\'applicazione '
                        'e carica il file .pem: «Verifica e salva» controlla '
                        'subito che sia tutto a posto.',
                  ),
                  if (ritorno != null) ...[
                    const SizedBox(height: 4),
                    _IndirizzoRitorno(indirizzo: ritorno),
                  ],
                  const SizedBox(height: 10),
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
                ],
              ),

              // ---------------------------------------------------------------
              SavySectionLabel('Collegare due conti', key: _dueConti),
              _Scheda(
                children: [
                  const _Testo(
                    'Succede a quasi tutti: il conto corrente in una banca e '
                    'la carta o il conto deposito in un\'altra. Savy li tiene '
                    'separati, e ogni conto della banca finisce in un conto '
                    'di Savy diverso.',
                  ),
                  const _Testo(
                    'Il secondo conto va collegato due volte: prima nel '
                    'pannello di Enable Banking, poi in Savy. Con l\'uso '
                    'gratuito l\'applicazione vede solo i conti elencati nel '
                    'pannello sotto «Linked accounts»; se il conto non c\'è, '
                    'Savy risponde che la banca non ha condiviso nessun conto.',
                  ),
                  const _Passo(
                    n: 1,
                    testo: 'Apri il pannello di Enable Banking e, nella scheda '
                        'dell\'applicazione che usi già con Savy, premi «Link '
                        'accounts». Non registrare un\'altra applicazione e '
                        'non serve «Request unrestriction».',
                  ),
                  const _Passo(
                    n: 2,
                    testo: 'Scegli la banca del nuovo conto, entra, conferma '
                        'nell\'app della banca se te lo chiede e torna al '
                        'browser. Quando chiede quali conti condividere, '
                        'selezionali tutti.',
                  ),
                  const _Passo(
                    n: 3,
                    testo: 'Controlla che sotto «Linked accounts» ci sia una '
                        'riga in più, con l\'IBAN del nuovo conto. Se non c\'è, '
                        'il collegamento non è riuscito: ripeti.',
                  ),
                  const _Passo(
                    n: 4,
                    testo:
                        'In Savy crea il conto che riceverà i movimenti, poi '
                        'in Collegamento banca premi «Collega una banca» e '
                        'scegli la stessa banca. Rifai l\'accesso con tutti i '
                        'conti selezionati e abbina il nuovo riquadro al conto '
                        'appena creato.',
                  ),
                  const _Caso(
                    titolo: 'Se il conto è in una banca già collegata',
                    testo: 'Al passo 4 scegli di nuovo quella banca: il nuovo '
                        'collegamento prende il posto del vecchio, e i conti '
                        'già abbinati restano dove li avevi messi.',
                  ),
                  const _Caso(
                    titolo: 'Un conto cointestato, o di un\'altra persona',
                    testo: 'Il consenso lo dà chi entra nella banca, con le '
                        'proprie credenziali. Per un conto cointestato basta '
                        'che entri uno dei due intestatari. Per il conto di '
                        'un\'altra persona serve che sia lei a completare '
                        'l\'accesso: Savy apre la pagina della banca, il resto '
                        'avviene lì.',
                  ),
                  const _Nota(
                    icona: Icons.account_balance_wallet_outlined,
                    colore: _coloreBanca,
                    testo: 'Crea prima i conti in Savy, uno per ogni conto '
                        'vero, e poi abbinali. Mandare due conti della banca '
                        'nello stesso conto di Savy mescola i movimenti e fa '
                        'sballare i saldi, perché ogni saldo si ricava dai '
                        'suoi movimenti.',
                  ),
                  const _Testo(
                    'Un conto che non vuoi in Savy si lascia su «Non '
                    'importare»: resta collegato presso la banca ma i suoi '
                    'movimenti non entrano.',
                  ),
                  const _Nota(
                    icona: Icons.help_outline_rounded,
                    colore: _coloreBanca,
                    testo: 'Manca un conto nell\'elenco? Non è fra i «Linked '
                        'accounts» del pannello di Enable Banking: collegalo '
                        'lì con «Link accounts», poi in Savy premi di nuovo '
                        '«Collega una banca» e scegli quella banca.',
                  ),
                  _Azione(
                    etichetta: 'Vai al collegamento',
                    onTap: () => context.go('/settings/bank'),
                  ),
                ],
              ),

              // ---------------------------------------------------------------
              const SavySectionLabel('Cosa arriva, e quando'),
              const _Scheda(
                children: [
                  _Testo(
                    'La prima volta la banca manda in genere gli ultimi 90 '
                    'giorni; alcune ne danno meno, e l\'esito '
                    'dell\'aggiornamento dice sempre quanti giorni sono '
                    'arrivati davvero. Dopo entrano solo i movimenti nuovi.',
                  ),
                  _Testo(
                    'Savy scarica da solo quando apri l\'app, al massimo ogni '
                    'sei ore: senza di te davanti, le banche permettono poche '
                    'letture al giorno. «Aggiorna i movimenti ora» serve '
                    'quando non vuoi aspettare.',
                  ),
                  _Testo(
                    'I movimenti ancora da contabilizzare non entrano: la '
                    'banca può cambiarne importo e data fino alla conferma. '
                    'Arrivano da soli all\'aggiornamento successivo.',
                  ),
                  _Testo(
                    'Un movimento già presente non viene mai inserito due '
                    'volte, nemmeno se arriva prima da un estratto conto e '
                    'poi dalla banca.',
                  ),
                  _Testo(
                    'Neanche se l\'hai scritto a mano: una spesa segnata in '
                    'Savy e poi mandata dalla banca con un altro nome, o '
                    'con la data di qualche giorno dopo, è riconosciuta '
                    'dallo stesso importo. Resta la tua, con il nome e la '
                    'categoria che avevi scelto.',
                  ),
                  _Testo(
                    'Il saldo del conto è quello della banca, più le spese '
                    'che hai segnato e la banca non ha ancora '
                    'contabilizzato. Se i movimenti in Savy non tornano con '
                    'quel saldo, il conto lo segnala con «Da controllare»: '
                    'quasi sempre è un movimento registrato due volte.',
                  ),
                  _Nota(
                    icona: Icons.event_busy_rounded,
                    colore: _coloreBanca,
                    testo: 'Il consenso dura fino a 180 giorni, poi la banca '
                        'lo fa scadere: è la legge, non una scelta di Savy. '
                        'Quando manca poco lo vedi nella schermata del '
                        'collegamento e lo rinnovi in un minuto, senza '
                        'perdere né i movimenti né gli abbinamenti.',
                  ),
                ],
              ),

              // ---------------------------------------------------------------
              SavySectionLabel('Se qualcosa non va', key: _problemi),
              const _Scheda(
                children: [
                  _Problema(
                    domanda: 'La banca dice che l\'indirizzo di ritorno non è '
                        'valido',
                    risposta: 'Fra gli «Allowed redirect URLs» manca '
                        'l\'indirizzo, o è scritto in modo diverso. Copialo '
                        'dalla schermata del collegamento e incollalo senza '
                        'aggiungere né togliere la barra finale.',
                  ),
                  _Problema(
                    domanda: 'Dopo l\'accesso non arriva nessun conto',
                    risposta:
                        'L\'applicazione vede solo i conti elencati sotto '
                        '«Linked accounts» nel pannello di Enable Banking. '
                        'Aprilo, premi «Link accounts» nella scheda '
                        'dell\'applicazione e collega il conto che ti '
                        'interessa, poi riprova da Savy.',
                  ),
                  _Problema(
                    domanda: 'Sono tornato in Savy ma non succede niente',
                    risposta: 'Il consenso arriva a Savy solo quando il '
                        'browser mostra la pagina «Fatto, torna su Savy». Se '
                        'sei uscito prima, torna nella scheda del browser e '
                        'aspetta che finisca di caricare. Se il server era '
                        'inattivo può volerci fino a un minuto.',
                  ),
                  _Problema(
                    domanda: 'Ho confermato nell\'app della banca e si è '
                        'fermato tutto',
                    risposta: 'Alcune banche chiedono di confermare nella '
                        'loro app e poi di tornare al browser per chiudere il '
                        'giro. Riapri la scheda del browser: è lì che il giro '
                        'si completa.',
                  ),
                  _Problema(
                    domanda: 'Mancano i movimenti più vecchi',
                    risposta: 'Savy tiene i movimenti dal 1° agosto 2026. '
                        'Quelli precedenti non entrano da nessuna parte — né '
                        'dalla banca, né dagli estratti conto — e il loro '
                        'effetto è già dentro il saldo di partenza del conto.',
                  ),
                  _Problema(
                    domanda: 'Ho sbagliato conto di Savy',
                    risposta: 'Cambia l\'abbinamento nel riquadro del conto: '
                        'da lì in poi i movimenti nuovi vanno dove dici tu. '
                        'Quelli già importati restano dove sono, e si '
                        'spostano uno per uno aprendoli dall\'elenco.',
                  ),
                  _Problema(
                    domanda: 'Voglio smettere',
                    risposta: '«Scollega» toglie il consenso a quella banca; '
                        '«Rimuovi l\'applicazione da questo dispositivo» '
                        'toglie ID e chiave. In entrambi i casi i movimenti '
                        'già importati restano: sono tuoi.',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Center(
                child: SavyLink(
                  label: 'Torna al collegamento',
                  onTap: () => context.go('/settings/bank'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// ELEMENTI
// =============================================================================

class _Scheda extends StatelessWidget {
  final List<Widget> children;

  const _Scheda({required this.children});

  @override
  Widget build(BuildContext context) {
    return SavyCard(
      radius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _Testo extends StatelessWidget {
  final String testo;

  const _Testo(this.testo);

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(
        testo,
        style: TextStyle(fontSize: 14, height: 1.5, color: p.ink2),
      ),
    );
  }
}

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
              style: TextStyle(fontSize: 14, height: 1.45, color: p.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Uno dei modi in cui ci si può trovare: titolo e cosa fare.
class _Caso extends StatelessWidget {
  final String titolo;
  final String testo;

  const _Caso({required this.titolo, required this.testo});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 3),
                child: Icon(Icons.subdirectory_arrow_right_rounded,
                    size: 16, color: _coloreBanca),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  titolo,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Padding(
            padding: const EdgeInsets.only(left: 24),
            child: Text(
              testo,
              style: TextStyle(fontSize: 14, height: 1.5, color: p.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

/// Una domanda che ci si fa davanti a un errore, e la risposta.
class _Problema extends StatelessWidget {
  final String domanda;
  final String risposta;

  const _Problema({required this.domanda, required this.risposta});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Theme(
      // Le linee del divisore dell'ExpansionTile disegnerebbero due righe
      // in più dentro una scheda che ha già il suo bordo.
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        iconColor: p.ink3,
        collapsedIconColor: p.ink3,
        title: Text(
          domanda,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
            height: 1.35,
            color: p.ink,
          ),
        ),
        children: [
          Text(
            risposta,
            style: TextStyle(fontSize: 14, height: 1.5, color: p.ink2),
          ),
        ],
      ),
    );
  }
}

class _IndirizzoRitorno extends StatelessWidget {
  final String indirizzo;

  const _IndirizzoRitorno({required this.indirizzo});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: p.chip,
        borderRadius: BorderRadius.circular(14),
      ),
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
                  indirizzo,
                  style: TextStyle(
                    fontSize: 13,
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
            onPressed: () {
              Clipboard.setData(ClipboardData(text: indirizzo));
              savySnack(context, 'Indirizzo copiato');
            },
          ),
        ],
      ),
    );
  }
}

class _Azione extends StatelessWidget {
  final String etichetta;
  final VoidCallback onTap;

  const _Azione({required this.etichetta, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 2),
        child: SavyPillButton(label: etichetta, onTap: onTap),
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
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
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
      ),
    );
  }
}
