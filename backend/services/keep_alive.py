"""
Tiene sveglio il servizio gratuito di Render.

Render ferma il backend dopo 15 minuti senza richieste, e il primo che apre
Savy aspetta 30-50 secondi il riavvio. Qui il backend chiama il proprio
/health dall'indirizzo pubblico a intervalli più brevi: per Render è una
richiesta in arrivo come le altre, e il quarto d'ora non scade mai.

Con un solo servizio acceso tutto il mese si resta dentro le 750 ore
gratuite: un mese ne ha al più 744.
"""
import asyncio
import os
from typing import Optional

import httpx
import structlog

logger = structlog.get_logger()


def indirizzo_da_svegliare(keep_alive_url: str) -> Optional[str]:
    """
    L'indirizzo pubblico del servizio, o None se non ce n'è uno.

    Render lo mette da sé in RENDER_EXTERNAL_URL. Fuori da Render la
    variabile non esiste e non parte niente: in locale e nei test il
    servizio non si addormenta.
    """
    url = (keep_alive_url or os.environ.get("RENDER_EXTERNAL_URL") or "").strip()
    return url.rstrip("/") or None


async def tieni_sveglio(url: str, minuti: int) -> None:
    """Chiama /health ogni `minuti` minuti, finché il servizio è acceso."""
    indirizzo = f"{url}/health"
    async with httpx.AsyncClient(timeout=30) as client:
        while True:
            await asyncio.sleep(minuti * 60)
            try:
                risposta = await client.get(indirizzo)
                if risposta.status_code >= 400:
                    logger.warning("keep_alive_status", status=risposta.status_code)
            except httpx.HTTPError as e:
                # Un ping perso non è grave: il prossimo arriva ben prima che
                # scada il quarto d'ora.
                logger.warning("keep_alive_failed", error=str(e))
