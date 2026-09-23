import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/providers/ai_provider.dart';
import '../../../../core/providers/bank_provider.dart';
import '../../../../core/providers/preferences_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/savy_palette.dart';
import '../../../../core/widgets/savy_widgets.dart';
import '../../../accounts/presentation/providers/accounts_provider.dart';

/// Un passo della guida: cosa si fa, perché, e dove andare per farlo.
class _Passo {
  final String id;
  final IconData icona;
  final Color colore;
  final String titolo;
  final String breve;
  final List<String> testo;
  final String? azione;
  final String? percorso;
  final String? azioneSecondaria;
  final String? percorsoSecondario;

  const _Passo({
    required this.id,
    required this.icona,
    required this.colore,
    required this.titolo,
    required this.breve,
    required this.testo,
    this.azione,
    this.percorso,
    this.azioneSecondaria,
    this.percorsoSecondario,
  });
}

const _passi = [
  _Passo(
    id: 'ai',
    icona: Icons.auto_awesome_rounded,
    colore: AppColors.primaryAccent,
    titolo: 'Collega il tuo modello AI',
    breve: 'Categorie automatiche, PDF e coach',
    testo: [
      'Con la chiave di un fornitore di intelligenza artificiale Savy '
          'propone la categoria di ogni movimento, legge gli estratti conto '
          'in PDF e il coach risponde alle tue domande sui soldi.',
      'La chiave resta su questo dispositivo: Savy non la salva sui propri '
          'server, la manda solo al fornitore che scegli.',
      'È facoltativa. Senza, le spese si riconoscono dai nomi dei negozi e '
          'il coach risponde con i calcoli sul tuo saldo.',
    ],
    azione: 'Aggiungi la chiave',
    percorso: '/settings/ai',
  ),
  _Passo(
    id: 'banca',
    icona: Icons.account_balance_rounded,
    colore: Color(0xFF0B3D91),
    titolo: 'Collega la banca',
    breve: 'I movimenti arrivano da soli',
    testo: [
      'Collegando la banca i movimenti arrivano da soli, senza esportare '
          'file. Savy passa da Enable Banking, un servizio autorizzato secondo '
          'la normativa europea sui pagamenti (PSD2), gratuito per uso '
          'personale.',
      'Serve una registrazione da fare una volta sola, circa un quarto '
          'd\'ora. La guida la spiega passo per passo, insieme ai casi '
          'particolari: due conti nella stessa banca, il consenso da '
          'rinnovare, i movimenti che non arrivano.',
    ],
    azione: 'Collega la banca',
    percorso: '/settings/bank',
    azioneSecondaria: 'Leggi la guida',
    percorsoSecondario: '/settings/bank/guida',
  ),
  _Passo(
    id: 'file',
    icona: Icons.upload_file_rounded,
    colore: Color(0xFF068559),
    titolo: 'Carica un estratto conto',
    breve: 'CSV, Excel o PDF dalla tua banca',
    testo: [
      'Se non vuoi collegare la banca, o per recuperare i mesi passati, '
          'esporta i movimenti dall\'app o dal sito della banca e caricali: '
          'CSV, Excel o PDF.',
      'Savy capisce da solo com\'è fatto il file e propone le categorie. I '
          'movimenti già registrati non vengono duplicati, quindi puoi '
          'ricaricare lo stesso periodo senza pensieri.',
      'Se puoi scegliere, preferisci CSV o Excel: sono più precisi del PDF.',
    ],
    azione: 'Carica un file',
    percorso: '/transactions/import',
  ),
  _Passo(
    id: 'categorie',
    icona: Icons.grid_view_rounded,
    colore: Color(0xFFC719C8),
    titolo: 'Sistema le categorie',
    breve: 'Nomi, colori, budget e ordine',
    testo: [
      'Savy parte con alcune categorie pronte: Alimentari, Trasporti, Casa '
          'e altre. Rinominale, cambiane icona e colore, aggiungine di tue o '
          'elimina quelle che non ti servono.',
      'A ogni categoria di spesa puoi dare un budget mensile: vedi quanto '
          'resta e ricevi un avviso quando lo sfori.',
      'Con le regole, un esercente finisce sempre nella stessa categoria: '
          '«Esselunga» in Alimentari, per esempio.',
    ],
    azione: 'Apri le categorie',
    percorso: '/categories',
    azioneSecondaria: 'Regole automatiche',
    percorsoSecondario: '/settings/rules',
  ),
  _Passo(
    id: 'trasferimenti',
    icona: Icons.swap_horiz_rounded,
    colore: AppColors.primary,
    titolo: 'Cos\'è un trasferimento',
    breve: 'Soldi che passano fra due conti tuoi',
    testo: [
      'Un trasferimento sposta soldi fra due conti tuoi: dal conto corrente '
          'alla carta prepagata, al conto risparmio, o ai contanti quando '
          'prelevi al bancomat.',
      'Non è una spesa né un\'entrata: un conto scende, l\'altro sale della '
          'stessa cifra e il totale non cambia. Nei report non conta fra le '
          'uscite; registrarlo come spesa gonfierebbe quelle del mese.',
      'Lo trovi nel modulo di un nuovo movimento, accanto a Entrata e '
          'Uscita, appena hai almeno due conti.',
    ],
  ),
  _Passo(
    id: 'report',
    icona: Icons.insights_rounded,
    colore: Color(0xFFAA5F04),
    titolo: 'Leggi il report dettagliato',
    breve: 'Dove vanno i soldi, mese per mese',
    testo: [
      'Il report dettagliato mostra dove sono andati i soldi, categoria per '
          'categoria, e come cambia la spesa nel tempo.',
      'Scegli un mese, un anno o un periodo qualsiasi, anche per un conto '
          'solo. Trovi il confronto con il periodo prima e la proiezione di '
          'come si chiuderà quello in corso.',
      'Diventa utile quando ci sono dei movimenti: collega la banca o carica '
          'un file, poi torna qui.',
    ],
    azione: 'Apri il report',
    percorso: '/analytics/deep-dive',
  ),
];

/// La guida ai primi passi, subito dopo la registrazione.
///
/// Non fa le cose al posto dell'utente: spiega a cosa serve ogni sezione e
/// ci porta, e al ritorno riprende dal passo in cui si era. Ogni passo si
/// può saltare, e la guida si riapre dalle impostazioni.
class PrimiPassiScreen extends ConsumerStatefulWidget {
  const PrimiPassiScreen({super.key});

  @override
  ConsumerState<PrimiPassiScreen> createState() => _PrimiPassiScreenState();
}

class _PrimiPassiScreenState extends ConsumerState<PrimiPassiScreen> {
  final _pagine = PageController();
  int _pagina = 0;

  /// I passi di cui l'utente ha aperto la sezione.
  final _visti = <String>{};

  // La pagina 0 è l'elenco, poi un passo per pagina.
  int get _totale => _passi.length + 1;

  @override
  void dispose() {
    _pagine.dispose();
    super.dispose();
  }

  /// I passi completati. Chiave AI e banca si leggono dallo stato vero,
  /// perché si possono aver sistemati anche fuori da qui; gli altri non
  /// lasciano traccia, e valgono fatti quando se ne è aperta la sezione.
  Set<String> _completati() => {
        // Aprire la schermata della chiave o della banca non basta.
        ..._visti.difference(const {'ai', 'banca'}),
        if (ref.watch(aiConfiguredProvider)) 'ai',
        if ((ref.watch(bankConnectionsProvider).valueOrNull ?? const [])
            .isNotEmpty)
          'banca',
      };

  void _vaiA(int pagina) => _pagine.animateToPage(
        pagina,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );

  Future<void> _apri(_Passo passo, String percorso) async {
    setState(() => _visti.add(passo.id));
    await context.push(percorso);
    // Al ritorno lo stato del collegamento può essere cambiato.
    if (passo.id == 'banca') ref.invalidate(bankConnectionsProvider);
  }

  Future<void> _fine() async {
    await ref.read(primiPassiProvider.notifier).completa();
    if (!mounted) return;
    // Riaperta dalle impostazioni si torna lì; dopo la registrazione non
    // c'è niente dietro, e si va alla dashboard.
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/dashboard');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    final ultima = _pagina == _totale - 1;
    final fatti = _completati();

    return Scaffold(
      body: SavyBackground(
        child: SafeArea(
          child: Column(
            children: [
              Padding(
                padding:
                    const EdgeInsets.fromLTRB(kSavyGutter, 12, kSavyGutter, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _pagina == 0
                            ? 'Primi passi'
                            : 'Passo $_pagina di ${_passi.length}',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.ink3,
                        ),
                      ),
                    ),
                    SavyLink(label: 'Salta la guida', onTap: _fine),
                  ],
                ),
              ),
              Padding(
                padding:
                    const EdgeInsets.fromLTRB(kSavyGutter, 10, kSavyGutter, 0),
                child: SavyProgressBar(
                  value: _pagina / (_totale - 1),
                  color: AppColors.primary,
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _pagine,
                  onPageChanged: (i) => setState(() => _pagina = i),
                  children: [
                    _Elenco(fatti: fatti, onApri: (i) => _vaiA(i + 1)),
                    for (final passo in _passi)
                      _PaginaPasso(
                        passo: passo,
                        fatto: fatti.contains(passo.id),
                        onApri: (percorso) => _apri(passo, percorso),
                        extra: passo.id == 'trasferimenti'
                            ? const _EsempioTrasferimento()
                            : null,
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                    kSavyGutter, 8, kSavyGutter, 16),
                child: Row(
                  children: [
                    if (_pagina > 0) ...[
                      SavyLink(
                        label: 'Indietro',
                        onTap: () => _vaiA(_pagina - 1),
                      ),
                      const SizedBox(width: 20),
                    ],
                    Expanded(
                      child: SavyPrimaryButton(
                        label: _pagina == 0
                            ? 'Iniziamo'
                            : ultima
                                ? 'Vai alla dashboard'
                                : 'Avanti',
                        onPressed: ultima ? _fine : () => _vaiA(_pagina + 1),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// La prima pagina: il benvenuto e cosa c'è da fare.
class _Elenco extends StatelessWidget {
  final Set<String> fatti;
  final ValueChanged<int> onApri;

  const _Elenco({required this.fatti, required this.onApri});

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return ListView(
      padding: const EdgeInsets.fromLTRB(kSavyGutter, 28, kSavyGutter, 12),
      children: [
        Text(
          'Benvenuto in Savy',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.6,
            color: p.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'Qualche minuto per mettere a punto l\'app. Ogni passo si può '
          'saltare, e questa guida la ritrovi in Impostazioni.',
          style: TextStyle(fontSize: 15, height: 1.45, color: p.ink2),
        ),
        const SizedBox(height: 22),
        for (var i = 0; i < _passi.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SavyCard(
              glass: true,
              padding: const EdgeInsets.all(14),
              onTap: () => onApri(i),
              child: Row(
                children: [
                  SavyIconTile(
                    icon: _passi[i].icona,
                    color: _passi[i].colore,
                    size: 40,
                    radius: 13,
                    iconSize: 20,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _passi[i].titolo,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: p.ink,
                          ),
                        ),
                        Text(
                          _passi[i].breve,
                          style: TextStyle(fontSize: 12.5, color: p.ink3),
                        ),
                      ],
                    ),
                  ),
                  if (fatti.contains(_passi[i].id))
                    Icon(Icons.check_circle_rounded, color: p.positive)
                  else
                    Icon(Icons.chevron_right_rounded, color: p.ink3),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _PaginaPasso extends StatelessWidget {
  final _Passo passo;
  final bool fatto;
  final ValueChanged<String> onApri;
  final Widget? extra;

  const _PaginaPasso({
    required this.passo,
    required this.fatto,
    required this.onApri,
    this.extra,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.savy;
    return ListView(
      padding: const EdgeInsets.fromLTRB(kSavyGutter, 28, kSavyGutter, 12),
      children: [
        Row(
          children: [
            SavyIconTile(
              icon: passo.icona,
              color: passo.colore,
              size: 56,
              radius: 18,
              iconSize: 28,
            ),
            const Spacer(),
            if (fatto) SavyBadge(text: 'FATTO', color: p.positive),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          passo.titolo,
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.5,
            color: p.ink,
          ),
        ),
        const SizedBox(height: 14),
        for (final paragrafo in passo.testo)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              paragrafo,
              style: TextStyle(fontSize: 15, height: 1.5, color: p.ink2),
            ),
          ),
        if (extra != null) ...[
          const SizedBox(height: 6),
          extra!,
        ],
        if (passo.azione != null) ...[
          const SizedBox(height: 14),
          SavyCard(
            color: passo.colore,
            border: Border.all(color: Colors.transparent),
            shadow: SavyPalette.glow(passo.colore, alpha: 0.28),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            onTap: () => onApri(passo.percorso!),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    passo.azione!,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const Icon(Icons.arrow_forward_rounded, color: Colors.white),
              ],
            ),
          ),
        ],
        if (passo.azioneSecondaria != null) ...[
          const SizedBox(height: 14),
          Center(
            child: SavyLink(
              label: passo.azioneSecondaria!,
              onTap: () => onApri(passo.percorsoSecondario!),
            ),
          ),
        ],
      ],
    );
  }
}

/// Due conti e i soldi che passano dall'uno all'altro: il totale resta
/// quello, ed è il punto da far capire.
class _EsempioTrasferimento extends ConsumerWidget {
  const _EsempioTrasferimento();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.savy;
    final conti = ref.watch(activeAccountsProvider);

    Widget conto(String nome, String variazione, Color colore) => Expanded(
          child: Column(
            children: [
              Text(
                nome,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.ink2,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                variazione,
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
        SavyCard(
          glass: true,
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Row(
                children: [
                  conto('Conto corrente', '− 50 €', p.negative),
                  const Icon(Icons.arrow_forward_rounded,
                      color: AppColors.primary),
                  conto('Contanti', '+ 50 €', p.positive),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Totale dei conti: invariato',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: p.ink3,
                ),
              ),
            ],
          ),
        ),
        if (conti.length < 2) ...[
          const SizedBox(height: 14),
          Center(
            child: SavyLink(
              label: 'Aggiungi un secondo conto',
              onTap: () => context.push('/accounts?nuovo=1'),
            ),
          ),
        ],
      ],
    );
  }
}
