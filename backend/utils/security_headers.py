"""
Le intestazioni di sicurezza delle risposte.

Quasi tutto quello che Savy risponde è JSON letto da un'app, dove queste
intestazioni non cambiano niente: sono difese pensate per una pagina dentro
un browser. Due pagine però ci sono — quelle che la banca mostra al ritorno
dall'autorizzazione — e lì contano davvero, perché ci arriva un browser
qualunque, spesso su un dispositivo che non è quello dell'utente.

Da qui la divisione in due gruppi. Quelle che valgono per ogni risposta
costano niente e chiudono la porta a un paio di comportamenti del browser
che non vogliamo mai; quelle strette si applicano solo all'HTML, dove hanno
un oggetto.

Le ha chieste la scansione di ZAP (.github/workflows/sicurezza.yml), che
senza segnalava otto avvisi. Nessuno di quegli avvisi era un buco: valgono
come igiene, non come tappo a una falla.
"""
from typing import Optional

from starlette.middleware.base import BaseHTTPMiddleware
from starlette.types import ASGIApp

from config import settings
from utils.pagina_ritorno import IMPRONTA_STILE

# Su ogni risposta, JSON compreso.
SEMPRE = {
    # Il browser deve credere al Content-Type che diciamo noi, invece di
    # indovinarlo dal contenuto: è il modo in cui una risposta di testo
    # controllata da un utente può finire interpretata come HTML.
    "X-Content-Type-Options": "nosniff",
    # Non mandare l'indirizzo di provenienza altrove. Gli URL di Savy
    # contengono identificativi di movimenti e di collegamenti bancari, e
    # non c'è motivo che finiscano nei log di qualcun altro.
    "Referrer-Policy": "no-referrer",
    # Nessuna delle funzioni del dispositivo serve a questa API.
    "Permissions-Policy": (
        "accelerometer=(), camera=(), geolocation=(), gyroscope=(), "
        "magnetometer=(), microphone=(), payment=(), usb=()"
    ),
    # cross-origin e non same-site: la PWA sta su un dominio
    # (savy.stefano-1806.workers.dev) e l'API su un altro
    # (savy-api.onrender.com). Con same-site il browser rifiuterebbe le
    # risposte e l'app smetterebbe di funzionare nel browser.
    "Cross-Origin-Resource-Policy": "cross-origin",
}

# Solo sulle pagine HTML: quelle del ritorno dalla banca e da Google.
SOLO_HTML = {
    # La pagina non carica niente da fuori e non ha script: l'unica cosa
    # che le serve è il proprio <style>. Non si concede però
    # 'unsafe-inline', che autorizzerebbe qualunque stile la pagina si
    # ritrovasse dentro, ma l'impronta di quello che ci abbiamo messo noi:
    # uno stile diverso da quello, comunque ci arrivi, viene scartato dal
    # browser. Tutto il resto è chiuso.
    "Content-Security-Policy": (
        f"default-src 'none'; style-src {IMPRONTA_STILE}; base-uri 'none'; "
        "form-action 'none'; frame-ancestors 'none'"
    ),
    # frame-ancestors della CSP fa già questo, ma i browser più vecchi
    # guardano solo qui.
    "X-Frame-Options": "DENY",
    "Cross-Origin-Opener-Policy": "same-origin",
    "Cross-Origin-Embedder-Policy": "require-corp",
}

# La documentazione interattiva carica JavaScript e fogli di stile da una
# CDN: la CSP qui sopra la lascerebbe bianca. Resta esclusa, ed è una
# scelta consapevole — se un giorno /docs dovesse sparire in produzione,
# quello è un discorso a parte da questo file.
SENZA_CSP = frozenset({"/docs", "/redoc", "/docs/oauth2-redirect"})


class SecurityHeadersMiddleware(BaseHTTPMiddleware):
    """Aggiunge le intestazioni di sicurezza a ogni risposta."""

    def __init__(self, app: ASGIApp, hsts_seconds: Optional[int] = None):
        super().__init__(app)
        # HSTS si manda solo in produzione, dove il traffico è già tutto in
        # HTTPS. In sviluppo si parla in chiaro con localhost, e un browser
        # che si ricordasse di pretendere HTTPS da quell'indirizzo
        # renderebbe l'ambiente locale irraggiungibile per mesi, anche
        # dopo aver tolto l'intestazione.
        self.hsts_seconds = hsts_seconds

    async def dispatch(self, request, call_next):
        response = await call_next(request)

        for nome, valore in SEMPRE.items():
            response.headers.setdefault(nome, valore)

        if self.hsts_seconds:
            response.headers.setdefault(
                "Strict-Transport-Security",
                f"max-age={self.hsts_seconds}; includeSubDomains",
            )

        tipo = response.headers.get("content-type", "")
        if tipo.startswith("text/html") and request.url.path not in SENZA_CSP:
            for nome, valore in SOLO_HTML.items():
                response.headers.setdefault(nome, valore)

        return response


def hsts_per_ambiente() -> Optional[int]:
    """Quanti secondi di HSTS, o None se non va mandato affatto."""
    return 31_536_000 if settings.is_production else None
