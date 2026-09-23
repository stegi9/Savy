"""
Accesso con Google.

Il percorso dell'utente:
1. avvio: l'app chiede di iniziare; il server prepara una riga d'attesa e
   restituisce la pagina di Google, uno `state` e un segreto;
2. consenso: l'utente sceglie l'account su Google, che lo rimanda a
   /auth/google/callback con un codice;
3. identità: il server scambia il codice con il token d'identità, trova o
   crea l'utente e segna la riga come riuscita;
4. ritiro: l'app, tornata in primo piano, presenta `state` e segreto e
   riceve i token di sessione.

L'indirizzo di ritorno punta al backend e non all'app per la stessa
ragione del collegamento alla banca: è l'unico raggiungibile allo stesso
modo da APK, PWA e browser.

Lo `state` da solo non basta a ritirare la sessione. Viaggia negli
indirizzi, quindi passa per la barra del browser, per la cronologia e per
i log di chiunque stia in mezzo; il segreto invece nasce nel server,
torna solo nella risposta all'app e non compare in nessun URL.
"""
import secrets
from datetime import datetime, timedelta
from typing import Optional, Tuple

import structlog
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from config import settings
from db.database import get_db
from models.google_auth import GoogleAuthRequest, impronta, nuovo_segreto
from models.user import User
from repositories.user_repository import UserRepository
from services.google_oauth import (
    GoogleOAuthError,
    ProfiloGoogle,
    indirizzo_autorizzazione,
    profilo_dal_codice,
)
from services.registrazione import nuovo_utente
from services.session_service import SessionService
from utils.pagina_ritorno import pagina
from utils.security import create_access_token

logger = structlog.get_logger()

router = APIRouter(prefix="/auth/google", tags=["Authentication"])

# Un accesso lasciato a metà non resta aperto: venti minuti bastano
# abbondantemente a scegliere un account, e oltre è quasi sempre un
# tentativo abbandonato.
ATTESA_MAX = timedelta(minutes=20)

SCADUTO = (
    "Questo tentativo di accesso non è più valido. Torna su Savy e premi di "
    "nuovo «Continua con Google»."
)
NON_CONFIGURATO = (
    "L'accesso con Google non è disponibile su questo server. Entra con email "
    "e password."
)


def _indirizzo_ritorno(request: Request) -> str:
    return str(request.url_for("google_callback"))


def _pulisci(db: Session) -> None:
    limite = datetime.utcnow() - ATTESA_MAX
    db.query(GoogleAuthRequest).filter(GoogleAuthRequest.created_at < limite).delete()


def _attiva() -> None:
    if not settings.google_login_enabled:
        raise HTTPException(status_code=503, detail=NON_CONFIGURATO)


@router.get("/config")
async def config():
    """
    Se l'accesso con Google è disponibile su questo server.

    L'app lo chiede prima di mostrare il pulsante: farlo comparire dove
    non può funzionare è peggio che non averlo.
    """
    return {"enabled": settings.google_login_enabled}


class StartRequest(BaseModel):
    device_name: Optional[str] = Field(None, max_length=100)


@router.post("/start")
async def start(
    body: StartRequest,
    request: Request,
    db: Session = Depends(get_db),
):
    """Apre un accesso e restituisce la pagina di Google."""
    _attiva()

    stato = secrets.token_urlsafe(24)
    segreto = nuovo_segreto()

    _pulisci(db)
    db.add(
        GoogleAuthRequest(
            state=stato,
            poll_hash=impronta(segreto),
            device_name=(body.device_name or "").strip()[:100] or None,
        )
    )
    db.commit()

    logger.info("google_login_started")
    return {
        "url": indirizzo_autorizzazione(_indirizzo_ritorno(request), stato),
        "state": stato,
        "poll_token": segreto,
    }


@router.get("/callback", name="google_callback", response_class=HTMLResponse)
async def callback(
    request: Request,
    state: Optional[str] = None,
    code: Optional[str] = None,
    error: Optional[str] = None,
    db: Session = Depends(get_db),
):
    """
    Dove Google rimanda l'utente. Non richiede login: ci arriva un browser
    qualunque, che a questo punto non ha ancora una sessione di Savy.
    """
    attesa = db.get(GoogleAuthRequest, state) if state else None
    if attesa is None:
        return pagina(
            "Accesso non riconosciuto",
            "Questo link non corrisponde a un accesso in corso, o è scaduto. "
            "Torna su Savy e riprova.",
            ok=False,
        )
    if attesa.user_id:
        # La pagina riaperta dalla cronologia: il codice è già stato speso,
        # e riprovarlo darebbe un errore su un accesso in realtà riuscito.
        return _riuscito()

    if not code:
        return _fallito(db, attesa, "Non hai completato l'accesso con Google.")

    try:
        profilo = await profilo_dal_codice(code, _indirizzo_ritorno(request))
    except GoogleOAuthError as e:
        return _fallito(db, attesa, e.message)

    try:
        utente, nuovo = _utente_per(db, profilo)
    except GoogleOAuthError as e:
        return _fallito(db, attesa, e.message)

    attesa.user_id = utente.id
    attesa.new_user = nuovo
    attesa.error = None
    db.commit()

    logger.info("google_login_authorized", user_id=utente.id)
    return _riuscito()


def _riuscito() -> HTMLResponse:
    return pagina(
        "Fatto, torna su Savy",
        "Google ha confermato chi sei. Torna nell'app: l'accesso si completa "
        "da solo. Puoi chiudere questa pagina.",
        ok=True,
    )


def _fallito(db: Session, attesa: GoogleAuthRequest, messaggio: str) -> HTMLResponse:
    attesa.error = messaggio[:255]
    db.commit()
    return pagina(
        "Accesso non riuscito",
        f"{messaggio} Torna su Savy per riprovare.",
        ok=False,
    )


def _utente_per(db: Session, profilo: ProfiloGoogle) -> Tuple[User, bool]:
    """Chi sta entrando: lo stesso di prima, o uno nuovo (il secondo valore)."""
    repo = UserRepository(db)

    # Prima il «sub»: è l'unica cosa che Google garantisce stabile. Chi
    # cambia indirizzo email deve ritrovare i suoi conti, non un account
    # vuoto.
    utente = db.query(User).filter(User.google_sub == profilo.sub).first()
    if utente is not None:
        if utente.email != profilo.email and profilo.email_verified:
            utente.email = profilo.email
            db.commit()
        return utente, False

    esistente = repo.get_by_email(profilo.email)
    if esistente is not None:
        # Unire i due account su un indirizzo che Google non ha verificato
        # significherebbe consegnare l'account di Savy a chiunque sappia
        # dichiarare l'email di un altro.
        if not profilo.email_verified:
            raise GoogleOAuthError(
                "Google non ha verificato questo indirizzo email, quindi non "
                "posso collegarlo a un account Savy che già esiste."
            )
        esistente.google_sub = profilo.sub
        esistente.email_verified = True
        db.commit()
        logger.info("google_collegato_a_account_esistente", user_id=esistente.id)
        return esistente, False

    if not profilo.email_verified:
        raise GoogleOAuthError(
            "Google non ha verificato questo indirizzo email. Registrati con "
            "email e password."
        )

    return nuovo_utente(
        db,
        email=profilo.email,
        full_name=profilo.name or profilo.email.split("@")[0],
        # Nessuna password: chi entra così non ne ha mai scelta una. Se la
        # vuole, la imposta dal recupero password.
        hashed_password=None,
        google_sub=profilo.sub,
        # Un indirizzo che Google ha verificato è verificato: chiedere
        # all'utente di confermarlo un'altra volta non aggiunge niente.
        email_verified=True,
    ), True


class SessionRequest(BaseModel):
    state: str = Field(..., min_length=1, max_length=64)
    poll_token: str = Field(..., min_length=1, max_length=128)


@router.post("/session")
async def session(
    body: SessionRequest,
    db: Session = Depends(get_db),
):
    """
    A che punto è l'accesso, e i token quando è pronto.

    L'app lo chiama a intervalli mentre aspetta. Finché Google non ha
    risposto la riga non ha un utente, e qui si dice soltanto «aspetta».
    """
    _attiva()

    attesa = db.get(GoogleAuthRequest, body.state)
    if attesa is None or attesa.created_at < datetime.utcnow() - ATTESA_MAX:
        raise HTTPException(status_code=404, detail=SCADUTO)
    # Confronto a tempo costante: il segreto è l'unica cosa che separa chi
    # ha iniziato l'accesso da chiunque abbia visto passare lo `state`.
    if not secrets.compare_digest(attesa.poll_hash, impronta(body.poll_token)):
        logger.warning("google_session_segreto_errato", state=body.state)
        raise HTTPException(status_code=404, detail=SCADUTO)

    if attesa.error:
        messaggio = attesa.error
        db.delete(attesa)
        db.commit()
        return {"status": "error", "message": messaggio}

    if not attesa.user_id:
        return {"status": "waiting"}

    utente = UserRepository(db).get_by_id(attesa.user_id)
    if utente is None:
        db.delete(attesa)
        db.commit()
        raise HTTPException(status_code=404, detail=SCADUTO)

    access_token = create_access_token(data={"sub": utente.id})
    refresh_token = SessionService(db).issue(utente, attesa.device_name)
    nuovo = bool(attesa.new_user)
    # La riga ha finito il suo lavoro: lasciarla in giro vorrebbe dire
    # lasciare in giro un modo per farsi dare un'altra sessione.
    db.delete(attesa)
    db.commit()

    logger.info("google_login_successful", user_id=utente.id)
    return {
        "status": "ready",
        "access_token": access_token,
        "refresh_token": refresh_token,
        "token_type": "bearer",
        "expires_in": 15 * 60,
        "user_id": utente.id,
        # L'app apre i primi passi solo a chi l'account l'ha appena creato.
        "new_user": nuovo,
    }
