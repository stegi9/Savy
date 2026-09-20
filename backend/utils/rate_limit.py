"""
Limitazione della frequenza delle richieste.

Il conteggio vive nella memoria del processo: sufficiente per un'istanza
sola, che è la forma in cui Savy gira sui piani gratuiti. Con più worker
ogni processo conta per conto proprio, quindi il limite effettivo si
moltiplica per il numero di worker: accettabile come protezione dagli
abusi, non adatto a far rispettare una quota commerciale.
"""
from datetime import datetime, timedelta
from typing import Dict, Tuple

import structlog
from fastapi import Request, status
from fastapi.responses import JSONResponse
from starlette.middleware.base import BaseHTTPMiddleware

from config import settings

logger = structlog.get_logger()

# Percorsi sempre liberi: servono al servizio di hosting per capire se
# l'applicazione è viva, e finirebbero per esaurire il limite da soli.
EXEMPT_PATHS = frozenset(
    {"/", "/health", "/health/detailed", "/docs", "/redoc", "/openapi.json"}
)

# Percorsi dove sbagliare non costa niente a chi prova e molto a chi
# subisce. Cento richieste al minuto vanno bene per un'app che carica una
# schermata; per chi tira a indovinare una password sono centoquarantamila
# tentativi al giorno, che su una password debole bastano. Questi hanno un
# contatore loro, molto più stretto, che si somma a quello generale.
PERCORSI_SENSIBILI = (
    "/api/v1/auth/login",
    "/api/v1/auth/register",
    "/api/v1/auth/password-reset/request",
    "/api/v1/auth/password-reset/confirm",
    "/api/v1/auth/resend-verification",
    "/api/v1/auth/verify-email",
    # Avviare un accesso con Google non richiede credenziali e lascia una
    # riga d'attesa: senza un limite, riempirla è gratis.
    "/api/v1/auth/google/start",
)


class RateLimitMiddleware(BaseHTTPMiddleware):
    """Finestra fissa per client, con intestazioni informative in risposta."""

    def __init__(
        self,
        app,
        calls: int = 100,
        period: int = 60,
        auth_calls: int = 10,
        auth_period: int = 300,
    ):
        super().__init__(app)
        self.calls = calls
        self.period = period
        self.auth_calls = auth_calls
        self.auth_period = auth_period
        self.clients: Dict[str, Tuple[int, datetime]] = {}
        # Contatore separato: se condividesse il primo, dieci tentativi di
        # accesso consumerebbero anche il budget delle schermate normali.
        self.auth_clients: Dict[str, Tuple[int, datetime]] = {}

    def _client_id(self, request: Request) -> str:
        """
        Identifica il chiamante.

        Dietro un reverse proxy — ed è il caso su Render, come dietro nginx —
        request.client.host è l'indirizzo del proxy, uguale per tutti: senza
        leggere X-Forwarded-For l'intera utenza condividerebbe un solo
        contatore e si bloccherebbe a vicenda.

        Da quale estremo della catena leggerlo, però, decide se questo
        limite esiste davvero. X-Forwarded-For è una lista che ogni proxy
        allunga in coda, e il primo elemento è quello che ha scritto il
        client: prenderlo significa lasciare che sia il chiamante a
        dichiarare la propria identità. Chi voleva provare password a
        raffica cambiava quel valore a ogni richiesta e non incontrava mai
        il limite. L'ultimo elemento, invece, lo ha scritto il proxy di
        cui ci fidiamo, e il chiamante non può toccarlo.

        `trusted_proxy_count` dice quanti proxy ci sono davanti: si legge
        quel tanti-esimo da destra. Se la catena è più corta di così, la
        richiesta non è arrivata da dove pensiamo e l'intestazione non
        viene creduta affatto.
        """
        n = settings.trusted_proxy_count
        indirizzo_reale = request.client.host if request.client else "unknown"

        if n <= 0:
            # Nessun proxy davanti: le intestazioni le può scrivere solo
            # chi chiama, quindi non valgono niente.
            return indirizzo_reale

        forwarded = request.headers.get("x-forwarded-for")
        if forwarded:
            catena = [p.strip() for p in forwarded.split(",") if p.strip()]
            if len(catena) >= n:
                return catena[-n]
            logger.warning(
                "xff_piu_corta_del_previsto",
                attesi=n,
                ricevuti=len(catena),
                path=request.url.path,
            )
            return indirizzo_reale

        # x-real-ip la riscrive il proxy a ogni passaggio, quindi non è
        # falsificabile allo stesso modo; resta un ripiego per le
        # configurazioni che non mandano X-Forwarded-For.
        real_ip = request.headers.get("x-real-ip")
        if real_ip:
            return real_ip.strip()
        return indirizzo_reale

    async def dispatch(self, request: Request, call_next):
        if request.url.path in EXEMPT_PATHS:
            return await call_next(request)

        client_id = self._client_id(request)
        now = datetime.now()

        if request.url.path in PERCORSI_SENSIBILI:
            rifiuto = self._controlla_sensibile(client_id, request, now)
            if rifiuto is not None:
                return rifiuto

        window = timedelta(seconds=self.period)

        count, window_start = self.clients.get(client_id, (0, now))
        if now - window_start > window:
            count, window_start = 0, now

        if count >= self.calls:
            retry_after = int((window_start + window - now).total_seconds()) + 1
            logger.warning(
                "rate_limit_exceeded",
                client_id=client_id,
                path=request.url.path,
                count=count,
            )
            # Una HTTPException sollevata qui non passa dai gestori di FastAPI:
            # arriverebbe al client come errore 500 invece che come 429. La
            # risposta va quindi costruita e restituita direttamente.
            return JSONResponse(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                content={
                    "success": False,
                    "detail": f"Troppe richieste. Riprova fra {retry_after} secondi.",
                },
                headers={
                    "Retry-After": str(retry_after),
                    "X-RateLimit-Limit": str(self.calls),
                    "X-RateLimit-Remaining": "0",
                },
            )

        count += 1
        self.clients[client_id] = (count, window_start)

        if len(self.clients) > 10_000:
            self._cleanup(now)

        response = await call_next(request)
        response.headers["X-RateLimit-Limit"] = str(self.calls)
        response.headers["X-RateLimit-Remaining"] = str(max(0, self.calls - count))
        response.headers["X-RateLimit-Reset"] = str(
            int((window_start + window).timestamp())
        )
        return response

    def _controlla_sensibile(self, client_id: str, request: Request, now: datetime):
        """
        Il contatore stretto sugli endpoint di autenticazione.

        Restituisce la risposta di rifiuto se il limite è superato, None
        altrimenti. Conta ogni richiesta, riuscita o meno: contare solo i
        fallimenti darebbe a chi prova un tentativo gratuito ogni volta che
        indovina, ed è proprio quel caso che non deve arrivare.
        """
        finestra = timedelta(seconds=self.auth_period)
        conteggio, inizio = self.auth_clients.get(client_id, (0, now))
        if now - inizio > finestra:
            conteggio, inizio = 0, now

        if conteggio >= self.auth_calls:
            fra_quanto = int((inizio + finestra - now).total_seconds()) + 1
            logger.warning(
                "limite_autenticazione_superato",
                client_id=client_id,
                path=request.url.path,
                count=conteggio,
            )
            return JSONResponse(
                status_code=status.HTTP_429_TOO_MANY_REQUESTS,
                content={
                    "success": False,
                    "detail": (
                        f"Troppi tentativi. Riprova fra {fra_quanto} secondi."
                    ),
                },
                headers={"Retry-After": str(fra_quanto)},
            )

        self.auth_clients[client_id] = (conteggio + 1, inizio)
        if len(self.auth_clients) > 10_000:
            scaduti = [
                cid
                for cid, (_, quando) in self.auth_clients.items()
                if now - quando > finestra * 2
            ]
            for cid in scaduti:
                del self.auth_clients[cid]
        return None

    def _cleanup(self, now: datetime) -> None:
        """Scarta i contatori di finestre ormai chiuse."""
        cutoff = timedelta(seconds=self.period * 2)
        expired = [
            client_id
            for client_id, (_, window_start) in self.clients.items()
            if now - window_start > cutoff
        ]
        for client_id in expired:
            del self.clients[client_id]
        logger.info("rate_limiter_cleanup", removed=len(expired))
