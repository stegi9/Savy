"""
Accesso con Google, lato server.

Si usa il flusso «authorization code» del web, non la libreria nativa di
Google: l'indirizzo di ritorno punta al backend, che è l'unico posto
raggiungibile allo stesso modo da APK, PWA e browser — la stessa ragione
per cui ci passa anche il collegamento alla banca. In più evita di dover
registrare un ID diverso per ogni piattaforma e di rigenerarlo a ogni
cambio di firma dell'APK.
"""
from typing import Any, Dict, Optional
from urllib.parse import urlencode

import httpx
import jwt
import structlog

from config import settings

logger = structlog.get_logger()

AUTORIZZAZIONE = "https://accounts.google.com/o/oauth2/v2/auth"
TOKEN = "https://oauth2.googleapis.com/token"
EMITTENTI = {"accounts.google.com", "https://accounts.google.com"}

TIMEOUT = httpx.Timeout(15.0)

# Nei test si sostituisce con un httpx.MockTransport.
transport: Optional[httpx.AsyncBaseTransport] = None


class GoogleOAuthError(Exception):
    """Qualcosa è andato storto parlando con Google."""

    def __init__(self, message: str):
        super().__init__(message)
        self.message = message


class ProfiloGoogle:
    """Chi è l'utente, secondo Google."""

    def __init__(self, sub: str, email: str, email_verified: bool, name: Optional[str]):
        self.sub = sub
        self.email = email
        self.email_verified = email_verified
        self.name = name


def indirizzo_autorizzazione(redirect_uri: str, state: str) -> str:
    """La pagina di Google da cui l'utente sceglie l'account."""
    parametri = {
        "client_id": settings.google_client_id,
        "redirect_uri": redirect_uri,
        "response_type": "code",
        # Il minimo che serve: chi è e come si chiama. Nessun accesso a
        # posta, contatti o file, che l'utente vedrebbe nella richiesta di
        # consenso e avrebbe ragione a rifiutare.
        "scope": "openid email profile",
        "state": state,
        # Nessun refresh token da Google: Savy gli chiede chi è l'utente
        # una volta sola, all'accesso, e poi usa le proprie sessioni.
        "access_type": "online",
        # Chi ha più account Google deve poter scegliere quale usare,
        # anche al secondo accesso.
        "prompt": "select_account",
    }
    return f"{AUTORIZZAZIONE}?{urlencode(parametri)}"


async def profilo_dal_codice(code: str, redirect_uri: str) -> ProfiloGoogle:
    """Scambia il codice che Google ha rimandato con l'identità dell'utente."""
    async with httpx.AsyncClient(transport=transport, timeout=TIMEOUT) as client:
        try:
            risposta = await client.post(
                TOKEN,
                data={
                    "code": code,
                    "client_id": settings.google_client_id,
                    "client_secret": settings.google_client_secret,
                    "redirect_uri": redirect_uri,
                    "grant_type": "authorization_code",
                },
            )
        except httpx.HTTPError as e:
            logger.warning("google_token_unreachable", error=str(e))
            raise GoogleOAuthError(
                "Non riesco a contattare Google. Riprova fra un momento."
            )

    if risposta.status_code != 200:
        logger.warning(
            "google_token_rifiutato",
            status=risposta.status_code,
            error=_errore(risposta),
        )
        raise GoogleOAuthError(
            "Google non ha confermato l'accesso. Riprova dall'inizio."
        )

    id_token = (risposta.json() or {}).get("id_token")
    if not id_token:
        raise GoogleOAuthError("Google non ha detto chi sei. Riprova dall'inizio.")
    return _profilo(id_token)


def _errore(risposta: httpx.Response) -> str:
    try:
        dati = risposta.json()
    except ValueError:
        return risposta.text[:200]
    return str(dati.get("error_description") or dati.get("error") or "")[:200]


def _profilo(id_token: str) -> ProfiloGoogle:
    """
    Legge il token d'identità.

    La firma non viene verificata contro le chiavi pubbliche di Google, e
    non è una dimenticanza: il token non arriva dal browser dell'utente ma
    dalla risposta di Google alla nostra richiesta, fatta poco fa, in TLS,
    con il nostro client secret. Chi potesse manometterla potrebbe anche
    sostituire le chiavi pubbliche. Quello che invece va controllato è che
    il token sia per noi e non ancora scaduto, perché quello dipende da
    cosa abbiamo chiesto, non da chi risponde.
    """
    try:
        dati: Dict[str, Any] = jwt.decode(
            id_token,
            # I tre «verify_» vanno scritti: con la firma disattivata PyJWT
            # spegne per conto suo anche tutti gli altri controlli, e il
            # token passerebbe qualunque cosa contenga.
            options={
                "verify_signature": False,
                "verify_exp": True,
                "verify_aud": True,
                "verify_iss": True,
                "require": ["exp", "aud", "iss"],
            },
            audience=settings.google_client_id,
            issuer=list(EMITTENTI),
            algorithms=["RS256"],
        )
    except jwt.InvalidTokenError as e:
        logger.warning("google_id_token_non_valido", error=str(e))
        raise GoogleOAuthError("La risposta di Google non è valida. Riprova.")

    sub = str(dati.get("sub") or "")
    email = str(dati.get("email") or "").lower().strip()
    if not sub or not email:
        raise GoogleOAuthError("Google non ha condiviso il tuo indirizzo email.")

    return ProfiloGoogle(
        sub=sub[:64],
        email=email,
        # Un indirizzo non verificato non prova niente: chiunque potrebbe
        # dichiarare l'email di un altro e prendersi il suo account Savy.
        email_verified=bool(dati.get("email_verified")),
        name=(str(dati.get("name")).strip() or None) if dati.get("name") else None,
    )
