# Savy

App di finanza personale: conti, movimenti, categorie con budget, bollette
ricorrenti, report e un coach AI a cui fare domande. Backend in Python
(FastAPI), app in Flutter per Android, iPhone (PWA) e web.

È online: backend su Render, database Postgres su Neon, app su Cloudflare.
L'APK Android si aggiorna da solo.

## Struttura

```
backend/    FastAPI + SQLAlchemy + Alembic. Test con pytest su SQLite.
frontend/   Flutter (Riverpod, go_router, Dio). Test con flutter test.
DEPLOY.md   Come è pubblicato e cosa fare per aggiornarlo.
```

## Avviare in locale

Serve Python 3.13 e Flutter 3.38.

**Backend**

```bash
cd backend
python -m venv .venv && .venv/Scripts/activate   # su Linux/Mac: source .venv/bin/activate
pip install -r requirements.txt
cp .env.example .env                              # DATABASE_URL, JWT_SECRET_KEY, CORS_ORIGINS
alembic upgrade head
uvicorn main:app --reload
```

Con `DATABASE_URL=sqlite:///./savy.db` funziona senza installare Postgres.
La documentazione delle API è su `http://localhost:8000/docs`.

**App**

```bash
cd frontend
flutter pub get
flutter run --dart-define=API_BASE_URL=http://localhost:8000
```

Senza `API_BASE_URL` l'app punta a un indirizzo di sviluppo ragionevole per
la piattaforma (l'emulatore Android usa `10.0.2.2`).

## Test

```bash
cd backend && pytest tests/ -q
cd frontend && flutter analyze --fatal-infos && flutter test
```

La CI (`.github/workflows/ci-cd.yml`) esegue le stesse cose a ogni push, e
verifica che ogni modifica ai modelli abbia la sua migrazione Alembic. Sul
ramo `main`, se tutto passa, compila e pubblica PWA e APK.

## Come funziona

**Conti e movimenti.** Ogni utente ha uno o più conti (corrente, carta,
contanti, risparmio). Il saldo di un conto si ricava dai movimenti: non
esiste un contatore aggiornato a mano. Le eccezioni sono due, e hanno la
stessa ragione — c'è una fonte più autorevole dei movimenti che Savy
conosce: l'investimento, che vale quanto dice il broker, e il conto
collegato alla banca, descritto qui sotto. I trasferimenti fra conti sono
movimenti con un conto di partenza e uno di destinazione, senza categoria.

**Saldo dalla banca.** Un conto collegato ha il saldo contabile che la
banca dichiara, più le spese scritte a mano che la banca non ha ancora
contabilizzato: coincide con l'app della banca a ogni aggiornamento, e una
spesa appena segnata si vede subito. Il saldo dei movimenti resta
calcolato a parte; se non torna, l'app lo segnala sul conto, perché quasi
sempre è un movimento doppio che i report contano. Il saldo si rilegge a
ogni aggiornamento chiesto dall'utente e, da solo, al massimo ogni dodici
ore: senza l'utente davanti le banche concedono poche letture al giorno.
Si spegne per un conto solo, per le banche che danno un numero che non è
il saldo.

**Movimenti scritti a mano e banca.** Una spesa segnata a mano e poi
mandata dalla banca è lo stesso movimento anche se la banca la chiama in
un altro modo o la data qualche giorno dopo: basta lo stesso importo, lo
stesso verso e fino a cinque giorni di distanza. La banca la conferma,
dandole la sua impronta, invece di aggiungerne una seconda. Resta il nome
e la categoria scelti dall'utente.

**Investimenti.** Un conto d'investimento ha due numeri: quanto si è
versato, che si ricava dai movimenti come per ogni conto, e quanto vale
oggi, che l'utente scrive leggendolo dal broker. Il patrimonio conta il
valore; la differenza è il rendimento. I movimenti con data successiva
all'ultimo valore scritto si sommano a quello, così un versamento si vede
subito.

**Movimenti dall'1 agosto 2026.** Savy non accetta movimenti precedenti,
né a mano né dalla banca né dagli estratti conto (`MOVIMENTI_DAL` nella
configurazione del backend, `kMovimentiDal` nell'app). Quelli più vecchi
li ha tolti una migrazione, spostandone l'effetto nel saldo di partenza:
nessun saldo è cambiato.

**Modifica dei movimenti.** Toccando un movimento si cambia tutto: tipo
(entrata, uscita, trasferimento), importo, nome, data, conto e categoria.
Un movimento arrivato dalla banca conserva la sua impronta, quindi la
sincronizzazione successiva non lo riscarica.

**Categorizzazione.** Alla creazione di un movimento si prova, in ordine:
le regole dell'utente («se l'esercente contiene ESSELUNGA → Spesa», che
nascono anche da ogni correzione manuale), poi il modello AI se l'utente
ha configurato una chiave. Altrimenti il movimento resta «da categorizzare».

**Report.** Un solo posto decide cosa si sta guardando: un mese, un anno
intero, o un intervallo scelto sul calendario; un conto o tutti; tutte le
categorie o solo alcune, compresi i movimenti senza categoria. Il report,
il report dettagliato e le categorie leggono quegli stessi filtri, quindi
i numeri delle tre schermate parlano sempre dello stesso periodo. Il
confronto è con la finestra di pari durata che finisce il giorno prima, e
la proiezione compare solo se il periodo non è ancora finito.

**Import CSV.** L'app legge l'estratto conto esportato dalla banca,
propone la mappatura delle colonne e la ricorda. Il backend salta i
movimenti già presenti, quindi reimportare lo stesso file non duplica
niente.

**AI.** Nessuna chiave sul server: ogni utente inserisce la propria
(Gemini, OpenAI, Anthropic e altri), che resta nel secure storage del
dispositivo e viaggia solo nelle richieste che la usano. Senza chiave tutto
funziona lo stesso, con le regole e il motore a regole del coach.

**Accesso.** Email e password, oppure Google. Con Google si esce nel
browser e si torna su una pagina del backend, come per la banca: è l'unico
indirizzo di ritorno raggiungibile allo stesso modo da APK, PWA e web.
L'app riconosce chi torna da un segreto che non è mai comparso in un URL.
Le credenziali di Google stanno sul server (`GOOGLE_CLIENT_ID` e
`GOOGLE_CLIENT_SECRET`): senza, il pulsante non compare e si entra con la
password. Chi entra con Google non ha una password finché non la imposta
dal recupero.

**Sessioni.** Un refresh token per dispositivo, in `refresh_tokens`:
accedere dal web non disconnette il telefono, e da Impostazioni si può
scollegare un dispositivo solo.

**Aggiornamento dell'APK.** La CI pubblica l'APK accanto alla PWA con un
manifesto `app/latest.json`. L'app lo legge all'avvio e, se la build online
è più recente, propone di scaricarla e installarla. Serve che l'APK sia
firmato con la stessa chiave: vedi [DEPLOY.md](DEPLOY.md), sezione 5.

## Pubblicare

Tutto parte da un `git push` su `main`: Render ricostruisce il backend,
GitHub Actions compila e carica PWA e APK su Cloudflare. I dettagli, i
segreti necessari e la procedura per la prima messa online sono in
[DEPLOY.md](DEPLOY.md).

## Convenzioni

- Il codice nuovo, i commenti e i messaggi di commit sono in italiano; i
  nomi degli identificatori seguono ciò che c'è intorno.
- I commenti spiegano perché, non cosa: il codice dice già cosa fa.
- Un commit per funzionalità, con nel messaggio il motivo della scelta.
- `flutter analyze --fatal-infos` e `dart format` devono passare: la CI li
  esegue con soglia zero.
