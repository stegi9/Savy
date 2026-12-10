"""
Collegamento diretto alla banca tramite Enable Banking.

Il percorso dell'utente:
1. verifica: l'app manda ID e chiave; si controlla che l'applicazione sia
   in Production, attiva, e che conosca il nostro indirizzo di ritorno;
2. autorizzazione: scelta la banca, Enable Banking restituisce la pagina
   da cui entrare nella banca; alla fine la banca rimanda a /bank/callback;
3. collegamento: l'app, tornata in primo piano, scambia il codice con una
   sessione e l'elenco dei conti, e ognuno si abbina a un conto di Savy;
4. sincronizzazione: i movimenti contabilizzati passano dall'import, che
   applica le regole e salta quelli già presenti.

L'indirizzo di ritorno punta al backend e non all'app perché è l'unico
raggiungibile allo stesso modo da APK, PWA e browser: su iPhone una PWA
installata non riceve i link, che si aprono in Safari.

Gli errori di Enable Banking non diventano mai un 401: l'app lo
interpreterebbe come sessione di Savy scaduta e farebbe uscire l'utente.
"""
import secrets
from collections import Counter
from datetime import date, datetime, timedelta, timezone
from decimal import Decimal
from typing import Optional

import structlog
from fastapi import APIRouter, Depends, HTTPException, Request
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, Field
from sqlalchemy.orm import Session

from api.dependencies.auth import get_current_user
from config import settings
from utils.pagina_ritorno import pagina as _pagina
from db.database import get_db
from models.bank import BankAccountLink, BankAuthRequest, BankConnection
from models.user import User
from repositories.category_repository import CategoryRepository
from repositories.merchant_rule_repository import MerchantRuleRepository
from services.account_service import AccountService
from services.ai.credentials import AiCredentials, ai_credentials
from services.enable_banking import (
    BankCredentials,
    EnableBankingClient,
    EnableBankingError,
    bank_credentials,
    RigaBanca,
    optional_bank_credentials,
    riga_da_transazione,
    saldo_contabile,
    saldo_disponibile,
)
from services.import_service import (
    PREFISSO_BANCA,
    ImportService,
    bank_fingerprint,
    fingerprint,
)
from services.statement_ai import categorize_rows

logger = structlog.get_logger()

router = APIRouter(prefix="/bank", tags=["bank"])

# La maggior parte delle banche concede 180 giorni; alcune meno, e in quel
# caso vale il loro limite.
CONSENSO_MAX_GIORNI = 180
# Senza PSD2 "forte" le banche danno di solito gli ultimi 90 giorni.
PRIMA_SYNC_GIORNI = 90
# Un movimento può essere contabilizzato qualche giorno dopo la data che
# riporta: si rilegge un tratto già letto, e l'import salta i doppioni.
SOVRAPPOSIZIONE_GIORNI = 7
ATTESA_MAX = timedelta(hours=1)
# Ogni quanto rileggere il saldo quando l'aggiornamento parte da solo.
# Senza l'utente davanti molte banche concedono quattro letture al giorno
# per conto, e i movimenti ne usano già una a ogni giro: il saldo si
# rilegge al massimo due volte al giorno, e sempre quando lo chiede
# l'utente, che conta come presente e non consuma quelle quattro.
SALDO_OGNI = timedelta(hours=12)
SCADUTO = (
    "Questo tentativo di collegamento non è più valido: dura un'ora. "
    "Tocca «Collega una banca» e riprova."
)


def _codice(riga: RigaBanca, giorno: date) -> str:
    # Codice, data e importo insieme: un codice da solo non è garantito
    # unico, e unire due spese vere sarebbe peggio di un doppione.
    return f"{riga.riferimento}|{giorno.isoformat()}|{riga.amount:.2f}"


def impronte_precedenti(account_id: str, riga: RigaBanca) -> list:
    """
    Le impronte che la riga aveva quando il movimento prendeva il giorno di
    contabilizzazione. Nessuna se i due giorni coincidono.
    """
    contabile = riga.data_contabile
    if contabile is None or contabile == riga.date:
        return []
    if riga.riferimento:
        return [bank_fingerprint(account_id, _codice(riga, contabile))]
    return [
        fingerprint(
            account_id,
            contabile,
            Decimal(str(riga.amount)),
            riga.merchant.strip(),
            PREFISSO_BANCA,
        )
    ]


def _errore(e: EnableBankingError) -> HTTPException:
    if e.status_code == 429:
        codice = 429
    elif e.status_code >= 500:
        codice = 502
    else:
        codice = 400
    return HTTPException(status_code=codice, detail=e.message)


def _indirizzo_ritorno(request: Request) -> str:
    return str(request.url_for("bank_callback"))


def _giorni(secondi) -> Optional[int]:
    try:
        return int(secondi) // 86400 or None
    except (TypeError, ValueError):
        return None


def _utc_ingenua(testo: Optional[str]) -> Optional[datetime]:
    if not testo:
        return None
    try:
        valore = datetime.fromisoformat(str(testo).replace("Z", "+00:00"))
    except ValueError:
        return None
    if valore.tzinfo is not None:
        valore = valore.astimezone(timezone.utc).replace(tzinfo=None)
    return valore


def _maschera(iban: Optional[str]) -> Optional[str]:
    if not iban:
        return None
    return f"•••• {iban[-4:]}"


def _connessione(c: BankConnection) -> dict:
    adesso = datetime.utcnow()
    return {
        "id": c.id,
        "aspsp_name": c.aspsp_name,
        "aspsp_country": c.aspsp_country,
        "valid_until": c.valid_until.isoformat(),
        "expired": c.valid_until <= adesso,
        "days_left": max(0, (c.valid_until - adesso).days),
        "last_synced_at": c.last_synced_at.isoformat() if c.last_synced_at else None,
        "accounts": [
            {
                "id": l.id,
                "name": l.name,
                "iban": _maschera(l.iban),
                "currency": l.currency,
                "account_id": l.account_id,
                "use_balance": bool(l.use_balance),
                "last_synced_on": l.last_synced_on.isoformat() if l.last_synced_on else None,
            }
            for l in c.links
        ],
    }


def _pulisci_attese(db: Session) -> None:
    limite = datetime.utcnow() - ATTESA_MAX
    db.query(BankAuthRequest).filter(BankAuthRequest.created_at < limite).delete()


def _conti_da_sessione(sessione: dict) -> list:
    # Le versioni precedenti dell'API davano solo gli uid in "accounts" e i
    # dettagli in "accounts_data": si accettano entrambe le forme.
    dettagli = {
        d.get("uid"): d for d in (sessione.get("accounts_data") or []) if isinstance(d, dict)
    }
    conti = []
    for voce in sessione.get("accounts") or []:
        if isinstance(voce, str):
            voce = dettagli.get(voce, {"uid": voce})
        if not isinstance(voce, dict) or not voce.get("uid"):
            continue
        conti.append(
            {
                "uid": str(voce["uid"])[:64],
                "iban": ((voce.get("account_id") or {}).get("iban") or None),
                "name": (voce.get("name") or voce.get("product") or None),
                "currency": voce.get("currency"),
                "identification_hash": voce.get("identification_hash"),
            }
        )
    return conti


def _chiave_conto(link: BankAccountLink) -> str:
    return link.identification_hash or link.iban or link.uid


def _scorda_saldo(db: Session, account_id: Optional[str], user_id: str) -> None:
    """
    Il conto di Savy smette di seguire il saldo della banca.

    Succede quando il conto della banca va altrove, quando l'utente spegne
    il saldo o scollega la banca. Lasciare lì l'ultimo saldo letto
    vorrebbe dire mostrarlo per sempre, sempre più vecchio, come se fosse
    quello di oggi: meglio tornare al saldo dei movimenti.
    """
    if not account_id:
        return
    conto = AccountService(db).repo.get(account_id, user_id)
    if conto is not None:
        conto.bank_balance = None
        conto.bank_balance_at = None


# ---------------------------------------------------------------------------
# Configurazione
# ---------------------------------------------------------------------------


@router.get("/redirect-url")
async def redirect_url(request: Request, current_user: User = Depends(get_current_user)):
    """L'indirizzo da incollare fra gli «Allowed redirect URLs»."""
    return {"redirect_url": _indirizzo_ritorno(request)}


@router.post("/verify")
async def verify(
    request: Request,
    current_user: User = Depends(get_current_user),
    credentials: BankCredentials = Depends(bank_credentials),
):
    """
    Controlla l'applicazione dell'utente prima di salvarla sul dispositivo.

    Ogni problema è descritto con l'azione da fare nel pannello di Enable
    Banking: sono gli errori che si fanno seguendo la guida, e scoprirli
    qui costa meno che scoprirli a metà di un'autorizzazione.
    """
    ritorno = _indirizzo_ritorno(request)
    try:
        app = await EnableBankingClient(credentials).application()
    except EnableBankingError as e:
        return {"ok": False, "redirect_url": ritorno, "problems": [e.message]}

    problemi = []
    ambiente = str(app.get("environment") or "").upper()
    if ambiente and ambiente != "PRODUCTION":
        problemi.append(
            "L'applicazione è in Sandbox, che usa banche finte. Registrane una "
            "nuova scegliendo Production."
        )
    if app.get("active") is False:
        problemi.append(
            "L'applicazione non è ancora attiva: nel pannello di Enable Banking "
            "premi «Activate by linking accounts» (poi «Link accounts») e "
            "collega il tuo conto."
        )
    if "redirect_urls" in app:
        indirizzi = [str(u).strip().rstrip("/") for u in app.get("redirect_urls") or []]
        if ritorno.rstrip("/") not in indirizzi:
            problemi.append(
                "Fra gli «Allowed redirect URLs» dell'applicazione manca "
                f"{ritorno}. Aggiungilo esattamente così."
            )

    return {
        "ok": not problemi,
        "name": app.get("name"),
        "environment": ambiente or None,
        "active": app.get("active"),
        "redirect_url": ritorno,
        "problems": problemi,
    }


@router.get("/aspsps")
async def aspsps(
    country: str = "IT",
    current_user: User = Depends(get_current_user),
    credentials: BankCredentials = Depends(bank_credentials),
):
    """Le banche disponibili in un paese."""
    try:
        elenco = await EnableBankingClient(credentials).aspsps(country.upper()[:2])
    except EnableBankingError as e:
        raise _errore(e)
    return {
        "aspsps": [
            {
                "name": a.get("name"),
                "country": a.get("country"),
                "logo": a.get("logo"),
                "max_consent_days": _giorni(a.get("maximum_consent_validity")),
            }
            for a in elenco
            if a.get("name")
        ]
    }


# ---------------------------------------------------------------------------
# Autorizzazione
# ---------------------------------------------------------------------------


class AuthRequest(BaseModel):
    aspsp_name: str = Field(..., min_length=1, max_length=100)
    country: str = Field("IT", min_length=2, max_length=2)


@router.post("/auth")
async def start_auth(
    body: AuthRequest,
    request: Request,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: BankCredentials = Depends(bank_credentials),
):
    """Apre l'autorizzazione e restituisce la pagina della banca."""
    client = EnableBankingClient(credentials)
    paese = body.country.upper()
    try:
        elenco = await client.aspsps(paese)
    except EnableBankingError as e:
        raise _errore(e)

    banca = next((a for a in elenco if a.get("name") == body.aspsp_name), None)
    if banca is None:
        raise HTTPException(
            status_code=404, detail="Questa banca non è fra quelle disponibili."
        )

    giorni = min(
        CONSENSO_MAX_GIORNI,
        _giorni(banca.get("maximum_consent_validity")) or CONSENSO_MAX_GIORNI,
    )
    # Qualche minuto di margine: una scadenza oltre il limite della banca,
    # anche di un secondo, viene rifiutata.
    scadenza = datetime.now(timezone.utc) + timedelta(days=giorni) - timedelta(minutes=10)
    stato = secrets.token_urlsafe(24)

    _pulisci_attese(db)
    db.add(
        BankAuthRequest(
            state=stato,
            user_id=current_user.id,
            aspsp_name=banca["name"],
            aspsp_country=paese,
        )
    )
    db.commit()

    try:
        risposta = await client.start_auth(
            aspsp_name=banca["name"],
            country=paese,
            redirect_url=_indirizzo_ritorno(request),
            state=stato,
            valid_until=scadenza,
        )
    except EnableBankingError as e:
        raise _errore(e)

    logger.info("bank_auth_started", user_id=current_user.id, aspsp=banca["name"])
    return {"url": risposta.get("url"), "state": stato, "consent_days": giorni}


@router.get("/callback", name="bank_callback", response_class=HTMLResponse)
async def callback(
    state: Optional[str] = None,
    code: Optional[str] = None,
    error: Optional[str] = None,
    error_description: Optional[str] = None,
    db: Session = Depends(get_db),
):
    """
    Dove la banca rimanda l'utente. Non richiede login: ci arriva un
    browser qualunque. Il codice da solo non serve a niente senza la
    chiave privata, che il server non ha.
    """
    attesa = db.get(BankAuthRequest, state) if state else None
    if attesa is None:
        return _pagina(
            "Collegamento non riconosciuto",
            "Questo link non corrisponde a un collegamento in corso, o è scaduto. "
            "Torna su Savy e riprova.",
            ok=False,
        )

    if code:
        attesa.code = code[:512]
        attesa.error = None
    elif attesa.code or attesa.connection_id:
        # La pagina della banca aperta due volte: il primo giro ha dato il
        # consenso, il secondo, lasciato a metà, torna con un errore. Quel
        # rifiuto non deve cancellare il consenso già ricevuto.
        pass
    else:
        attesa.error = (error_description or error or "Autorizzazione annullata.")[:255]
    db.commit()

    if code or attesa.code or attesa.connection_id:
        return _pagina(
            "Fatto, torna su Savy",
            "La banca ha dato il consenso. Torna nell'app: il collegamento si "
            "completa da solo. Puoi chiudere questa pagina.",
            ok=True,
        )
    return _pagina(
        "La banca non ha dato il consenso",
        f"{attesa.error} Torna su Savy per riprovare.",
        ok=False,
    )


@router.get("/auth/{state}")
async def auth_status(
    state: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """A che punto è un'autorizzazione: l'app lo chiede mentre aspetta."""
    attesa = db.get(BankAuthRequest, state)
    if attesa is None or attesa.user_id != current_user.id:
        raise HTTPException(status_code=404, detail=SCADUTO)
    if attesa.connection_id:
        return {"status": "connected"}
    if attesa.code:
        return {"status": "authorized"}
    if attesa.error:
        return {"status": "error", "message": attesa.error}
    return {"status": "waiting"}


class ConnectRequest(BaseModel):
    state: str = Field(..., min_length=1, max_length=64)


@router.post("/connections")
async def complete_connection(
    body: ConnectRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: BankCredentials = Depends(bank_credentials),
):
    """Scambia il codice della banca con una sessione e l'elenco dei conti."""
    attesa = db.get(BankAuthRequest, body.state)
    if attesa is None or attesa.user_id != current_user.id:
        raise HTTPException(status_code=404, detail=SCADUTO)
    if attesa.connection_id:
        # Già completato da una richiesta precedente dell'app, per esempio
        # prima che il sistema la chiudesse: si restituisce quello.
        gia = db.get(BankConnection, attesa.connection_id)
        if gia is not None and gia.user_id == current_user.id:
            return _connessione(gia)
        raise HTTPException(status_code=404, detail=SCADUTO)
    if not attesa.code:
        if attesa.error:
            raise HTTPException(status_code=400, detail=attesa.error)
        raise HTTPException(
            status_code=409,
            detail=(
                "La banca non ha ancora confermato. Completa l'accesso nella "
                "pagina della banca, poi torna qui."
            ),
        )

    client = EnableBankingClient(credentials)
    try:
        sessione = await client.create_session(attesa.code)
    except EnableBankingError as e:
        # Il codice vale una volta sola: dopo un rifiuto non si riprova con
        # lo stesso, e chi chiede l'esito deve leggere questo messaggio.
        _fallita(db, attesa, e.message)
        raise _errore(e)

    session_id = str(sessione.get("session_id") or "")
    conti = _conti_da_sessione(sessione)
    if not session_id or not conti:
        if session_id:
            await _chiudi_sessione(client, session_id)
        messaggio = (
            "La banca non ha condiviso nessun conto. Con l'uso gratuito, "
            "Enable Banking dà accesso solo ai conti elencati sotto «Linked "
            "accounts» nel suo pannello: nella scheda dell'applicazione premi "
            "«Link accounts», collega questo conto e riprova."
        )
        _fallita(db, attesa, messaggio)
        raise HTTPException(status_code=400, detail=messaggio)

    scadenza = _utc_ingenua((sessione.get("access") or {}).get("valid_until")) or (
        datetime.utcnow() + timedelta(days=PRIMA_SYNC_GIORNI)
    )

    # Rinnovare il consenso a una banca già collegata sostituisce il vecchio
    # collegamento, ma ogni conto resta abbinato dove l'utente l'aveva messo.
    vecchie = (
        db.query(BankConnection)
        .filter(
            BankConnection.user_id == current_user.id,
            BankConnection.aspsp_name == attesa.aspsp_name,
            BankConnection.aspsp_country == attesa.aspsp_country,
        )
        .all()
    )
    abbinamenti = {}
    for vecchia in vecchie:
        for link in vecchia.links:
            if link.account_id:
                abbinamenti[_chiave_conto(link)] = (
                    link.account_id,
                    link.last_synced_on,
                    link.use_balance,
                )
        if vecchia.session_id != session_id:
            await _chiudi_sessione(client, vecchia.session_id)
        db.delete(vecchia)

    connessione = BankConnection(
        user_id=current_user.id,
        session_id=session_id[:64],
        aspsp_name=attesa.aspsp_name,
        aspsp_country=attesa.aspsp_country,
        valid_until=scadenza,
    )
    for conto in conti:
        link = BankAccountLink(
            user_id=current_user.id,
            uid=conto["uid"],
            iban=(conto["iban"] or None) and conto["iban"][:34],
            name=(conto["name"] or None) and conto["name"][:140],
            currency=(conto["currency"] or None) and str(conto["currency"])[:3],
            identification_hash=(conto["identification_hash"] or None)
            and str(conto["identification_hash"])[:255],
        )
        precedente = abbinamenti.get(_chiave_conto(link))
        if precedente:
            # Anche la scelta sul saldo sopravvive al rinnovo: chi l'ha
            # spento perché la banca lo dava sbagliato non deve scoprirlo
            # riacceso sei mesi dopo.
            link.account_id, link.last_synced_on, link.use_balance = precedente
        connessione.links.append(link)

    db.add(connessione)
    db.flush()
    # La riga resta, con il collegamento prodotto: una seconda richiesta
    # dell'esito deve trovarlo, non sentirsi dire «scaduto».
    attesa.connection_id = connessione.id
    attesa.code = None
    db.commit()
    db.refresh(connessione)

    logger.info(
        "bank_connected",
        user_id=current_user.id,
        aspsp=connessione.aspsp_name,
        accounts=len(conti),
    )
    return _connessione(connessione)


def _fallita(db: Session, attesa: BankAuthRequest, messaggio: str) -> None:
    attesa.code = None
    attesa.error = messaggio[:255]
    db.commit()


async def _chiudi_sessione(client: EnableBankingClient, session_id: str) -> None:
    # Chiudere la sessione presso la banca è cortesia: se non riesce, il
    # consenso scade comunque da solo.
    try:
        await client.delete_session(session_id)
    except EnableBankingError:
        pass


# ---------------------------------------------------------------------------
# Collegamenti e sincronizzazione
# ---------------------------------------------------------------------------


@router.get("/connections")
async def list_connections(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    connessioni = (
        db.query(BankConnection)
        .filter(BankConnection.user_id == current_user.id)
        .order_by(BankConnection.created_at)
        .all()
    )
    return {"connections": [_connessione(c) for c in connessioni]}


class LinkUpdate(BaseModel):
    # Presente e vuoto significa «non importare»; assente, lascia com'è.
    account_id: Optional[str] = None
    use_balance: Optional[bool] = None


@router.put("/links/{link_id}")
async def update_link(
    link_id: str,
    body: LinkUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Abbina un conto della banca a un conto di Savy, o lo scollega."""
    link = (
        db.query(BankAccountLink)
        .filter(BankAccountLink.id == link_id, BankAccountLink.user_id == current_user.id)
        .first()
    )
    if link is None:
        raise HTTPException(status_code=404, detail="Conto della banca non trovato")

    # Prima si poteva cambiare solo il conto, e l'app lo mandava sempre:
    # ora che c'è anche il saldo, un campo assente non va confuso con uno
    # vuoto, altrimenti spegnere il saldo scollegherebbe il conto.
    if "account_id" in body.model_fields_set:
        nuovo = body.account_id or None
        if nuovo and AccountService(db).repo.get(nuovo, current_user.id) is None:
            raise HTTPException(status_code=404, detail="Conto non trovato")

        if nuovo != link.account_id:
            _scorda_saldo(db, link.account_id, current_user.id)
            link.account_id = nuovo
            # Su un conto diverso si riparte dai 90 giorni, come la prima volta.
            link.last_synced_on = None

    if body.use_balance is not None and body.use_balance != link.use_balance:
        link.use_balance = body.use_balance
        if not body.use_balance:
            _scorda_saldo(db, link.account_id, current_user.id)
    db.commit()
    db.refresh(link)
    return _connessione(link.connection)


@router.post("/links/{link_id}/balance")
async def align_balance(
    link_id: str,
    request: Request,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: BankCredentials = Depends(bank_credentials),
):
    """
    Rilegge adesso il saldo di un conto della banca e ci allinea Savy.

    Quando non si può, risponde perché invece di tacere: il saldo automatico
    si ferma in silenzio in più casi, e l'utente vede solo due numeri
    diversi senza sapere quale dei casi è il suo.
    """
    link = (
        db.query(BankAccountLink)
        .filter(BankAccountLink.id == link_id, BankAccountLink.user_id == current_user.id)
        .first()
    )
    if link is None:
        raise HTTPException(status_code=404, detail="Conto della banca non trovato")

    servizio = AccountService(db)
    conto = servizio.repo.get(link.account_id, current_user.id) if link.account_id else None
    if conto is None:
        raise HTTPException(
            status_code=400,
            detail="Questo conto della banca non è abbinato a un conto di Savy: "
            "sceglilo nel riquadro, poi riallinea.",
        )
    if link.connection.valid_until <= datetime.utcnow():
        raise HTTPException(
            status_code=400,
            detail="Il consenso è scaduto: ricollega la banca, poi riallinea.",
        )

    prima = servizio.describe(conto)["current_balance"]
    # L'utente l'ha chiesto ed è davanti all'app: per la banca è presente,
    # e la lettura non consuma quelle concesse all'aggiornamento automatico.
    psu = None
    if request.client:
        psu = {
            "Psu-Ip-Address": request.client.host,
            "Psu-User-Agent": request.headers.get("user-agent", "")[:255],
        }
    try:
        saldi = await EnableBankingClient(credentials).balances(link.uid, psu)
    except EnableBankingError as e:
        raise _errore(e)
    contabile = saldo_contabile(saldi)
    disponibile = saldo_disponibile(saldi)

    altri = (
        db.query(BankAccountLink)
        .filter(
            BankAccountLink.user_id == current_user.id,
            BankAccountLink.account_id == conto.id,
            BankAccountLink.use_balance.is_(True),
            BankAccountLink.id != link.id,
        )
        .count()
    )
    motivo = None
    if contabile is None:
        motivo = (
            "La banca non ha dato il saldo di questo conto. Il saldo in Savy "
            "resta la somma dei movimenti: se non torna, correggi il saldo di "
            "partenza del conto."
        )
    elif not link.use_balance:
        motivo = (
            "Su questo conto «Saldo dalla banca» è spento, quindi Savy usa la "
            "somma dei movimenti. Accendilo per seguire il saldo della banca."
        )
    elif altri:
        motivo = (
            "Allo stesso conto di Savy è abbinato anche un altro conto della "
            "banca: i due saldi andrebbero sommati, e Savy non lo fa. Abbina "
            "ogni conto della banca a un conto di Savy diverso."
        )
    elif conto.account_type == "investment":
        motivo = (
            "Per un investimento il saldo è il valore di mercato che scrivi "
            "tu, non quello della banca."
        )

    if motivo is None:
        conto.bank_balance = contabile
        conto.bank_balance_at = datetime.utcnow()
        db.commit()
        db.refresh(conto)

    logger.info(
        "bank_balance_aligned",
        user_id=current_user.id,
        aligned=motivo is None,
        has_booked=contabile is not None,
    )
    return {
        "aligned": motivo is None,
        "reason": motivo,
        "account_name": conto.name,
        "booked": float(contabile) if contabile is not None else None,
        "available": float(disponibile) if disponibile is not None else None,
        "savy_before": prima,
        "savy_after": servizio.describe(conto)["current_balance"],
    }


@router.post("/sync")
async def sync(
    request: Request,
    manual: bool = False,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: BankCredentials = Depends(bank_credentials),
    ai: AiCredentials | None = Depends(ai_credentials),
):
    """
    Scarica i movimenti nuovi di tutti i conti abbinati.

    Un conto che dà errore non ferma gli altri: l'esito elenca cosa è
    entrato, quali consensi sono scaduti e cosa non ha funzionato.
    """
    client = EnableBankingClient(credentials)
    # Solo quando l'ha chiesto l'utente: l'aggiornamento automatico non ha
    # nessuno davanti, e dichiararlo presente sarebbe falso.
    psu = None
    if manual and request.client:
        psu = {
            "Psu-Ip-Address": request.client.host,
            "Psu-User-Agent": request.headers.get("user-agent", "")[:255],
        }
    conti_savy = AccountService(db).repo
    importer = ImportService(db)
    categorie = CategoryRepository(db).get_user_categories(current_user.id)
    regole = MerchantRuleRepository(db)

    oggi = date.today()
    adesso = datetime.utcnow()
    vuoto = {
        "imported": 0,
        "skipped_duplicates": 0,
        "needs_review": 0,
        "redated": 0,
        "matched_manual": 0,
        "recoded": 0,
    }
    totale = dict(vuoto)
    per_conto, scadute, errori = [], [], []

    connessioni = (
        db.query(BankConnection).filter(BankConnection.user_id == current_user.id).all()
    )

    # Il saldo di un conto di Savy segue la banca solo se un solo conto
    # della banca ci finisce dentro. Con due, andrebbero sommati — ma se
    # uno dei due ha il consenso scaduto la somma sarebbe a metà, e
    # sembrerebbe giusta. La guida dice di non farlo; qui non si indovina.
    abbinati = Counter(
        l.account_id
        for c in connessioni
        for l in c.links
        if l.account_id and l.use_balance
    )
    saldi_letti: dict = {}
    for connessione in connessioni:
        if connessione.valid_until <= adesso:
            scadute.append(connessione.aspsp_name)
            continue

        for link in connessione.links:
            if not link.account_id or conti_savy.get(link.account_id, current_user.id) is None:
                continue

            dal = (
                link.last_synced_on - timedelta(days=SOVRAPPOSIZIONE_GIORNI)
                if link.last_synced_on
                else oggi - timedelta(days=PRIMA_SYNC_GIORNI)
            )
            # Prima di quel giorno l'import scarterebbe tutto comunque:
            # chiederlo alla banca consuma letture per niente.
            dal = max(dal, settings.movimenti_dal)
            try:
                transazioni, complete = await client.transactions(link.uid, dal, psu)
            except EnableBankingError as e:
                errori.append(f"{connessione.aspsp_name}: {e.message}")
                continue

            righe, gia_viste = [], set()
            in_attesa = ripetute = 0
            for transazione in transazioni:
                riga = riga_da_transazione(transazione)
                if riga is None:
                    if (transazione.get("status") or "BOOK").upper() != "BOOK":
                        in_attesa += 1
                    continue
                riga.impronte_precedenti = impronte_precedenti(link.account_id, riga)
                if riga.riferimento:
                    riga.impronta = bank_fingerprint(
                        link.account_id, _codice(riga, riga.date)
                    )
                    # La stessa voce ripetuta dalla banca, per esempio a
                    # cavallo fra due pagine, è un movimento solo.
                    if riga.impronta in gia_viste:
                        ripetute += 1
                        continue
                    gia_viste.add(riga.impronta)
                righe.append(riga)

            esito = dict(vuoto)
            if righe:
                assegnate = await categorize_rows(
                    righe,
                    categorie,
                    rules=regole,
                    user_id=current_user.id,
                    credentials=ai,
                )
                for riga, categoria in zip(righe, assegnate):
                    riga.category_id = categoria
                esito = importer.import_rows(
                    current_user.id,
                    link.account_id,
                    righe,
                    prefisso=PREFISSO_BANCA,
                    extra={"source": "bank", "bank": connessione.aspsp_name},
                    # Solo se la banca ha mandato tutto: da una lettura
                    # interrotta mancano movimenti che non sono cambiati.
                    riletti_dal=dal if complete else None,
                )

            link.last_synced_on = oggi
            for chiave in totale:
                totale[chiave] += esito.get(chiave, 0)

            saldo = None
            conto_savy = conti_savy.get(link.account_id, current_user.id)
            if (
                link.use_balance
                and abbinati[link.account_id] == 1
                and conto_savy.account_type != "investment"
                and (
                    manual
                    or conto_savy.bank_balance_at is None
                    or adesso - conto_savy.bank_balance_at >= SALDO_OGNI
                )
            ):
                try:
                    saldo = saldo_contabile(await client.balances(link.uid, psu))
                except EnableBankingError as e:
                    # Il saldo è un di più: se la banca non lo dà, i
                    # movimenti sono comunque entrati, e il conto resta
                    # sull'ultimo saldo letto. Non è un errore da mostrare.
                    logger.info(
                        "bank_balance_unavailable",
                        user_id=current_user.id,
                        status=e.status_code,
                    )
                if saldo is not None:
                    saldi_letti[link.account_id] = saldo
            date_ricevute = [r.date for r in righe]
            # Quello che la banca ha mandato davvero: senza, l'utente non può
            # capire se «90 giorni» sono arrivati o se la banca ne dà meno.
            per_conto.append(
                {
                    "bank": connessione.aspsp_name,
                    "name": link.name,
                    **esito,
                    "requested_from": dal.isoformat(),
                    "received": len(righe),
                    "pending": in_attesa,
                    "repeated": ripetute,
                    "first_date": min(date_ricevute).isoformat() if date_ricevute else None,
                    "last_date": max(date_ricevute).isoformat() if date_ricevute else None,
                    "bank_balance": float(saldo) if saldo is not None else None,
                }
            )
        connessione.last_synced_at = adesso

    # Il saldo si fissa dopo aver importato i movimenti, con l'ora di
    # adesso: tutto ciò che è entrato dalla banca in questo giro è già
    # dentro il numero che la banca ha dato.
    for account_id, saldo in saldi_letti.items():
        conto = conti_savy.get(account_id, current_user.id)
        if conto is not None:
            conto.bank_balance = saldo
            conto.bank_balance_at = adesso

    db.commit()
    logger.info(
        "bank_synced",
        user_id=current_user.id,
        errors=len(errori),
        expired=len(scadute),
        **totale,
    )
    return {**totale, "accounts": per_conto, "expired": scadute, "errors": errori}


@router.delete("/connections/{connection_id}")
async def delete_connection(
    connection_id: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: Optional[BankCredentials] = Depends(optional_bank_credentials),
):
    """Scollega una banca. I movimenti già importati restano."""
    connessione = (
        db.query(BankConnection)
        .filter(
            BankConnection.id == connection_id,
            BankConnection.user_id == current_user.id,
        )
        .first()
    )
    if connessione is None:
        raise HTTPException(status_code=404, detail="Collegamento non trovato")

    if credentials is not None:
        await _chiudi_sessione(EnableBankingClient(credentials), connessione.session_id)
    for link in connessione.links:
        _scorda_saldo(db, link.account_id, current_user.id)
    db.delete(connessione)
    db.commit()
    return {"deleted": True}
