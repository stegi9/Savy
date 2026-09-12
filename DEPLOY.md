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
   `backend/render.yaml` e prepara il servizio da solo.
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
3. Impostazioni di build:

   | Campo | Valore |
   |---|---|
   | Framework preset | None |
   | Build command | vedi sotto |
   | Build output directory | `frontend/build/web` |

   Comando di build, con il tuo indirizzo di Render:

   ```bash
   cd frontend && flutter build web --release --no-web-resources-cdn --dart-define=API_BASE_URL=https://savy-api.onrender.com
   ```

   Cloudflare non ha Flutter preinstallato. Se il comando fallisce, la via
   più semplice è compilare sul tuo computer e caricare la cartella:

   ```bash
   cd frontend
   ./build_release.sh https://savy-api.onrender.com
   ```

   poi su Cloudflare **Upload assets** e trascina `frontend/build/web`.

4. Annota l'indirizzo, tipo `https://savy.pages.dev`.

### Chiudere il cerchio

Torna su Render, **Environment**, e imposta:

| Variabile | Valore |
|---|---|
| `CORS_ORIGINS` | `https://savy.pages.dev` |
| `FRONTEND_URL` | `https://savy.pages.dev` |

Senza questo passaggio il browser blocca ogni chiamata dell'app al backend,
e l'app sembra rotta senza dire perché. Render riavvia da solo.

---

## 4. APK per gli amici con Android

```bash
cd frontend
./build_release.sh https://savy-api.onrender.com
```

Trovi i file in `frontend/build/app/outputs/flutter-apk/`. Manda
`app-arm64-v8a-release.apk`: va bene per tutti i telefoni degli ultimi
otto anni circa.

Pubblicalo come **Release** su GitHub invece di mandarlo su WhatsApp, che
ricomprime i file: chi lo installa deve autorizzare una volta le "origini
sconosciute".

---

## Il servizio che si addormenta

Render ferma il backend dopo 15 minuti senza richieste. Il primo che apre
Savy dopo una pausa aspetta 30-50 secondi.

Per attenuarlo, un ping gratuito ogni 10 minuti nelle ore in cui lo usate:
crea un monitor HTTP su [uptimerobot.com](https://uptimerobot.com) che
chiami `https://savy-api.onrender.com/health`.

> Attenzione: un ping continuo, 24 ore su 24, consuma le 750 ore mensili in
> circa 31 giorni. Con un solo servizio ci stai dentro, ma di poco. Se
> l'attesa dà davvero fastidio, il piano a 7 dollari al mese la elimina.

---

## Aggiornare

- **Backend**: `git push` su `main`, Render ricostruisce da solo.
- **App**: ricompila e ricarica su Cloudflare, oppure lascia fare a
  Cloudflare se hai collegato il repository. Chi ha la PWA installata
  riceve la versione nuova alla successiva apertura.
- **Android**: ricompila l'APK e ripubblica la release.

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
