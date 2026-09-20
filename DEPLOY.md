# Mettere Savy online, gratis

Tre servizi, nessuna carta di credito, zero euro l'anno.

| Cosa | Dove | Perché |
|---|---|---|
| Database | [Neon](https://neon.tech) | Postgres gratuito che non scade. Quello di Render viene cancellato dopo 30 giorni. |
| Backend | [Render](https://render.com) | 750 ore al mese. Si addormenta dopo 15 minuti di inattività. |
| App | [Cloudflare Pages](https://pages.cloudflare.com) | Banda illimitata, HTTPS incluso, distribuita in tutto il mondo. |

Da fare una volta sola. Conta circa quaranta minuti, quasi tutti di attesa.

---

## 1. Database su Neon

1. Registrati su [neon.tech](https://neon.tech) con l'account GitHub.
2. **Create project**: nome `savy`, regione **Europe (Frankfurt)** — vicina
   all'Italia e dentro l'Unione Europea.
3. Copia la **Connection string**. Ha questa forma:

   ```
   postgresql://utente:password@ep-qualcosa.eu-central-1.aws.neon.tech/savy?sslmode=require
   ```

   Tienila da parte: serve al passo successivo. Il backend converte da solo
   il prefisso nella forma che si aspetta la libreria, quindi incollala così
   com'è.

> Il piano gratuito dà 0,5 GB. Sono centinaia di migliaia di transazioni:
> non è un limite che incontrerai.

---

## 2. Backend su Render

1. Registrati su [render.com](https://render.com) con GitHub.
2. **New → Blueprint**, scegli il repository `Savy`. Render legge
   `render.yaml` e prepara il servizio da solo.
3. Ti chiede i valori che il file lascia vuoti di proposito:

   | Variabile | Valore |
   |---|---|
   | `DATABASE_URL` | la stringa copiata da Neon |
   | `CORS_ORIGINS` | lascia vuoto per ora, si compila al passo 3 |
   | `FRONTEND_URL` | come sopra |

   `JWT_SECRET_KEY` viene generata da Render: non toccarla mai più, perché
   cambiarla disconnetterebbe tutti.

4. **Apply**. Il primo avvio impiega qualche minuto: costruisce l'immagine,
   applica le migrazioni e poi parte.
5. Annota l'indirizzo che ti assegna, tipo `https://savy-api.onrender.com`,
   e verifica che risponda:

   ```
   https://savy-api.onrender.com/health
   ```

   Deve rispondere `{"status": "healthy", ...}`.

---

## 3. App su Cloudflare Pages

1. Registrati su [pages.cloudflare.com](https://pages.cloudflare.com).
2. **Create a project → Connect to Git**, scegli `Savy`.
3. **L'ambiente di build di Cloudflare non ha Flutter.** Va installato
   dentro il comando stesso. In **Settings → Build**:

   | Campo | Valore |
   |---|---|
   | Root directory | `/` |
   | Build output directory | `frontend/build/web` |

   Build command, su una riga sola, con il tuo indirizzo di Render:

   ```bash
   git clone --depth 1 -b 3.38.5 https://github.com/flutter/flutter.git "$HOME/flutter" && export PATH="$HOME/flutter/bin:$PATH" && cd frontend && flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=https://savy-api.onrender.com
   ```

   Conta 4-6 minuti a build, perché l'SDK viene riscaricato ogni volta. Il
   limite del piano gratuito è 20 minuti, quindi c'è margine.

4. Annota l'indirizzo, tipo `https://savy.stefano-1806.workers.dev`.

### Le rotte interne dell'app

`wrangler.jsonc`, nella radice del repository, dice a Cloudflare di servire
`frontend/build/web` e di restituire `index.html` per qualunque indirizzo
sconosciuto.

Non va aggiunto anche un file `_redirects` con `/* /index.html 200`: quella
è la forma che usa Cloudflare **Pages**, mentre questo progetto è un
**Worker**. Workers legge quella regola come un ciclo infinito, perché
gestisce già da sé la rimozione di `.html` e `/index`, e rifiuta l'intera
pubblicazione.

Quella seconda parte non è un dettaglio: Savy gestisce la navigazione dentro
l'app, quindi `/dashboard` e `/settings/ai` non corrispondono ad alcun file
sul server. Senza, ricaricare la pagina su una di quelle rotte darebbe 404 —
ed è proprio ciò che fa l'app installata sulla schermata Home, che riparte
sempre dall'ultimo indirizzo visitato.

### Se preferisci non compilare su Cloudflare

Compila sul tuo computer e carica la cartella a mano:

```bash
cd frontend
./build_release.sh https://savy-api.onrender.com
```

poi su Cloudflare **Upload assets** e trascina `frontend/build/web`.

Oppure lascia compilare a GitHub Actions, che Flutter ce l'ha già in cache, e
fagli caricare il risultato: servono i segreti `CLOUDFLARE_API_TOKEN` e
`CLOUDFLARE_ACCOUNT_ID` nel repository.

### Chiudere il cerchio

Torna su Render, **Environment**, e imposta:

| Variabile | Valore |
|---|---|
| `CORS_ORIGINS` | `https://savy.stefano-1806.workers.dev` |
| `FRONTEND_URL` | `https://savy.stefano-1806.workers.dev` |

Senza questo passaggio il browser blocca ogni chiamata dell'app al backend,
e l'app sembra rotta senza dire perché. Render riavvia da solo.

---

## 4. Accesso con Google (facoltativo)

Senza questa sezione Savy funziona: si entra con email e password, e il
pulsante «Continua con Google» non compare nemmeno. Serve se lo vuoi.

Le credenziali sono del server, non dell'utente: Google le lega
all'indirizzo di ritorno, che è quello del backend ed è lo stesso per
tutti.

1. Vai su [console.cloud.google.com](https://console.cloud.google.com),
   crea un progetto e apri **API e servizi → Schermata consenso OAuth**.
   Tipo di utente **Esterno**, nome dell'app «Savy», email di assistenza
   la tua. Non servono ambiti: quelli che Savy chiede — nome e indirizzo
   email — sono gli ambiti di base, che non vanno dichiarati né
   verificati.
2. **Credenziali → Crea credenziali → ID client OAuth**, tipo
   **Applicazione web**. In *URI di reindirizzamento autorizzati* incolla
   esattamente:

   ```
   https://savy-api.onrender.com/api/v1/auth/google/callback
   ```

   Un carattere di differenza e Google rifiuta l'accesso con
   `redirect_uri_mismatch`.
3. Google mostra un ID client e un client secret. Mettili su Render,
   **Environment**:

   | Variabile | Valore |
   |---|---|
   | `GOOGLE_CLIENT_ID` | `...apps.googleusercontent.com` |
   | `GOOGLE_CLIENT_SECRET` | il segreto mostrato da Google |

   Il backend le legge all'avvio: finché mancano entrambe risponde
   «spento» all'app, che non mostra il pulsante.
4. Finché la schermata di consenso è in **Test**, solo gli account
   elencati fra gli *Utenti di test* possono entrare. Per aprirla a tutti
   la si pubblica, e per i soli ambiti di base Google non chiede nessuna
   verifica.

Chi entra con Google non ha una password: se un giorno ne vuole una, la
imposta da «Password dimenticata?». E chi si era già registrato con email
e password ritrova lo stesso account, purché l'indirizzo sia lo stesso e
Google lo dia per verificato.

---

## 5. APK per gli amici con Android

L'APK lo compila GitHub Actions a ogni push su `main`, lo firma con la tua
chiave e lo pubblica su Cloudflare accanto alla PWA, in `/app/savy.apk`,
insieme a un manifesto `/app/latest.json`. **L'app installata lo legge
all'avvio e, se online c'è una build più nuova, propone di aggiornarsi**:
scarica l'APK e lo passa all'installer di Android. Chi ha Savy sul
telefono non deve più scaricare niente a mano.

Perché funzioni servono quattro segreti nel repository, in
**Settings → Secrets and variables → Actions**:

| Segreto | Cosa contiene |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | `frontend/android/savy-release.jks` codificato: `base64 -w0 savy-release.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | la password che sta in `frontend/android/key.properties` |
| `CLOUDFLARE_API_TOKEN` | token con permesso *Workers Scripts: Edit*, da **My Profile → API Tokens → Create Token → Edit Cloudflare Workers** |
| `CLOUDFLARE_ACCOUNT_ID` | lo trovi nella barra laterale della dashboard Cloudflare, sotto *Workers & Pages* |

`API_BASE_URL` c'era già.

Poi, su Cloudflare, **spegni le build automatiche del progetto** (Settings
→ Builds → *Disable automatic deployments*): da adesso pubblica GitHub
Actions, e la build di Cloudflare — che non ha l'APK — sovrascriverebbe la
cartella cancellandolo.

> **La chiave di firma è l'unica cosa irreversibile.** Android accetta un
> aggiornamento solo se è firmato con la stessa chiave dell'app installata.
> Se perdi `savy-release.jks` o la sua password, chi ha Savy dovrà
> disinstallarla e reinstallarla da zero. Conserva i due file fuori dal
> repository, in un posto da cui puoi recuperarli.

Il primo APK va installato a mano: scaricalo dagli artefatti del workflow
(**Actions → l'ultima esecuzione → apk**) oppure da
`https://savy.stefano-1806.workers.dev/app/savy.apk`. Da lì in poi si aggiorna da solo.

Per compilare in locale, con la stessa chiave:

```bash
cd frontend
./build_release.sh https://savy-api.onrender.com
```

Trovi i file in `frontend/build/app/outputs/flutter-apk/`; un APK locale ha
numero di build 1, quindi vedrà subito l'aggiornamento a quello pubblicato.

---

## Il servizio che si addormenta

Render ferma il backend dopo 15 minuti senza richieste, e il primo che apre
Savy dopo una pausa aspetterebbe 30-50 secondi.

**Non serve fare niente: il backend si tiene sveglio da solo.** All'avvio
legge `RENDER_EXTERNAL_URL`, che Render imposta per ogni servizio, e ogni 10
minuti chiama il proprio `/health` da quell'indirizzo pubblico. Nei log
compare `keep_alive_started` all'avvio. Con `KEEP_ALIVE_URL` si può indicare
un altro indirizzo, con `KEEP_ALIVE_MINUTES` cambiare l'intervallo (sotto i
15).

> Un servizio acceso 24 ore su 24 consuma al massimo 744 ore in un mese di
> 31 giorni: dentro le 750 gratuite, ma solo con **un** servizio. Se ne
> aggiungi un secondo sul piano gratuito, le ore finiscono prima della fine
> del mese.

Se il ping interno non bastasse (per esempio dopo un'interruzione di
Render), un monitor HTTP gratuito su [uptimerobot.com](https://uptimerobot.com)
che chiami `https://savy-api.onrender.com/health` ogni 10 minuti fa lo
stesso lavoro da fuori.

---

## Aggiornare

Basta un `git push` su `main`:

- **Backend**: Render ricostruisce da solo.
- **PWA**: GitHub Actions la compila e la carica su Cloudflare. Chi la ha
  installata riceve la versione nuova alla successiva apertura.
- **Android**: lo stesso workflow pubblica l'APK; l'app installata lo
  scopre all'avvio e propone di aggiornarsi.

---

## Le migrazioni del database

Vengono applicate da sole all'avvio del container. Dopo aver modificato un
modello, genera la migrazione e mettila nel commit:

```bash
cd backend
alembic revision --autogenerate -m "descrizione della modifica"
alembic upgrade head          # provala in locale prima di pubblicare
```

La CI controlla che non esistano modelli modificati senza la migrazione
corrispondente, così la dimenticanza non arriva in produzione.
