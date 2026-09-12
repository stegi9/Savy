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

logger = structlog.get_logger()

# Percorsi sempre liberi: servono al servizio di hosting per capire se
# l'applicazione è viva, e finirebbero per esaurire il limite da soli.
EXEMPT_PATHS = frozenset(
    {"/", "/health", "/health/detailed", "/docs", "/redoc", "/openapi.json"}
)


class RateLimitMiddleware(BaseHTTPMiddleware):
    """Finestra fissa per client, con intestazioni informative in risposta."""

    def __init__(self, app, calls: int = 100, period: int = 60):
        super().__init__(app)
        self.calls = calls
        self.period = period
        self.clients: Dict[str, Tuple[int, datetime]] = {}

    def _client_id(self, request: Request) -> str:
        """
        Identifica il chiamante.

        Dietro un reverse proxy — ed è il caso su Render, come dietro nginx —
        request.client.host è l'indirizzo del proxy, uguale per tutti: senza
        leggere X-Forwarded-For l'intera utenza condividerebbe un solo
        contatore e si bloccherebbe a vicenda.
        """
        forwarded = request.headers.get("x-forwarded-for")
        if forwarded:
            # Il primo indirizzo della catena è il client originale.
            return forwarded.split(",")[0].strip()
        real_ip = request.headers.get("x-real-ip")
        if real_ip:
            return real_ip.strip()
        return request.client.host if request.client else "unknown"

    async def dispatch(self, request: Request, call_next):
        if request.url.path in EXEMPT_PATHS:
            return await call_next(request)

        client_id = self._client_id(request)
        now = datetime.now()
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
