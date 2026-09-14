"""
Enable Banking: lettura dei conti via PSD2 con l'applicazione dell'utente.

Savy non ha un contratto con Enable Banking. Ogni utente registra la propria
applicazione, gratuita per uso personale, e ci collega i propri conti; a
ogni richiesta l'app manda l'ID dell'applicazione e la chiave privata, qui
si firma il JWT che Enable Banking chiede e a fine richiesta non ne resta
traccia. Come per la chiave AI, niente di tutto questo va scritto: né nel
database, né su disco, né nei log.
"""
import base64
import time
from dataclasses import dataclass
from datetime import date, datetime
from decimal import Decimal, InvalidOperation
from typing import Any, Optional

import httpx
import jwt
import structlog
from cryptography.hazmat.primitives.serialization import load_pem_private_key
from fastapi import Header, HTTPException

logger = structlog.get_logger()

API_URL = "https://api.enablebanking.com"

HEADER_APP_ID = "X-Bank-App-Id"
# La chiave è un PEM su più righe: in un'intestazione HTTP le righe a capo
# non sono ammesse, quindi viaggia codificata in base64.
HEADER_KEY = "X-Bank-Key"

# Nei test si sostituisce con un httpx.MockTransport.
transport: Optional[httpx.AsyncBaseTransport] = None

# Una banca che restituisce mesi di movimenti a pagine piccole non deve
# tenere occupata la richiesta all'infinito.
MAX_PAGINE = 50


@dataclass(frozen=True)
class BankCredentials:
    app_id: str
    private_key: str

    def __repr__(self) -> str:
        # Come per le credenziali AI: l'oggetto può finire in una traccia di
        # eccezione, e la rappresentazione predefinita stamperebbe la chiave.
        return f"BankCredentials(app_id={self.app_id!r}, private_key=<nascosta>)"

    __str__ = __repr__


class EnableBankingError(Exception):
    """Enable Banking ha rifiutato la richiesta; il messaggio è per l'utente."""

    def __init__(self, status_code: int, message: str):
        super().__init__(message)
        self.status_code = status_code
        self.message = message


def parse_credentials(
    app_id: Optional[str], key_b64: Optional[str]
) -> Optional[BankCredentials]:
    """Credenziali dalle intestazioni; None se l'app non le ha mandate."""
    if not app_id and not key_b64:
        return None
    app_id = (app_id or "").strip()
    if not app_id or not key_b64:
        raise HTTPException(
            status_code=400,
            detail="Servono sia l'ID dell'applicazione sia il file della chiave (.pem).",
        )
    try:
        pem = base64.b64decode(key_b64, validate=True).decode("utf-8")
        load_pem_private_key(pem.encode("utf-8"), password=None)
    except Exception:
        raise HTTPException(
            status_code=400,
            detail=(
                "Il file della chiave non è valido: serve il file .pem scaricato "
                "quando hai registrato l'applicazione su Enable Banking."
            ),
        )
    return BankCredentials(app_id=app_id, private_key=pem)


async def bank_credentials(
    x_bank_app_id: Optional[str] = Header(default=None, alias=HEADER_APP_ID),
    x_bank_key: Optional[str] = Header(default=None, alias=HEADER_KEY),
) -> BankCredentials:
    """Dipendenza FastAPI per gli endpoint che parlano con Enable Banking."""
    credenziali = parse_credentials(x_bank_app_id, x_bank_key)
    if credenziali is None:
        raise HTTPException(
            status_code=400,
            detail=(
                "Su questo dispositivo manca l'applicazione Enable Banking: "
                "aggiungila in Impostazioni › Collegamento banca."
            ),
        )
    return credenziali


async def optional_bank_credentials(
    x_bank_app_id: Optional[str] = Header(default=None, alias=HEADER_APP_ID),
    x_bank_key: Optional[str] = Header(default=None, alias=HEADER_KEY),
) -> Optional[BankCredentials]:
    return parse_credentials(x_bank_app_id, x_bank_key)


def _messaggio(risposta: httpx.Response) -> str:
    try:
        corpo = risposta.json()
    except ValueError:
        corpo = {}
    dettaglio = ""
    if isinstance(corpo, dict):
        dettaglio = str(corpo.get("message") or corpo.get("detail") or "").strip()

    if risposta.status_code == 401:
        return (
            "Enable Banking non accetta le credenziali: controlla che l'ID e il "
            "file .pem siano della stessa applicazione."
        )
    if risposta.status_code == 403:
        return (
            "Enable Banking nega l'accesso: il consenso potrebbe essere scaduto, "
            "oppure il conto non è collegato all'applicazione (nel pannello di "
            "Enable Banking, «Activate by linking accounts»)."
            + (f" Dettaglio: {dettaglio}" if dettaglio else "")
        )
    if risposta.status_code == 429:
        return (
            "La banca limita il numero di letture, spesso a quattro al giorno: "
            "riprova più tardi."
        )
    return "Enable Banking ha risposto con un errore" + (
        f": {dettaglio}" if dettaglio else "."
    )


class EnableBankingClient:
    def __init__(self, credentials: BankCredentials):
        self._credentials = credentials

    def _token(self) -> str:
        adesso = int(time.time())
        return jwt.encode(
            {
                "iss": "enablebanking.com",
                "aud": "api.enablebanking.com",
                "iat": adesso,
                "exp": adesso + 3600,
            },
            self._credentials.private_key,
            algorithm="RS256",
            headers={"kid": self._credentials.app_id},
        )

    async def _chiama(
        self,
        metodo: str,
        percorso: str,
        *,
        params: Optional[dict] = None,
        json: Optional[dict] = None,
        extra_headers: Optional[dict] = None,
    ) -> Any:
        async with httpx.AsyncClient(
            base_url=API_URL, transport=transport, timeout=40
        ) as client:
            try:
                risposta = await client.request(
                    metodo,
                    percorso,
                    params=params,
                    json=json,
                    headers={
                        **(extra_headers or {}),
                        "Authorization": f"Bearer {self._token()}",
                    },
                )
            except httpx.HTTPError:
                raise EnableBankingError(
                    502, "Enable Banking non risponde. Riprova tra qualche minuto."
                )
        if risposta.status_code >= 400:
            # Senza questa riga, un rifiuto si vede solo come il messaggio
            # tradotto per l'utente. Il corpo di Enable Banking non contiene
            # la chiave né il token, che viaggiano solo nella richiesta.
            logger.warning(
                "enable_banking_error",
                method=metodo,
                path=percorso.split("/")[1] if "/" in percorso else percorso,
                status=risposta.status_code,
                body=risposta.text[:500],
            )
            raise EnableBankingError(risposta.status_code, _messaggio(risposta))
        return risposta.json() if risposta.content else None

    async def application(self) -> dict:
        return await self._chiama("GET", "/application") or {}

    async def aspsps(self, country: str) -> list:
        dati = await self._chiama(
            "GET",
            "/aspsps",
            params={"country": country, "psu_type": "personal", "service": "AIS"},
        )
        return (dati or {}).get("aspsps") or []

    async def start_auth(
        self,
        *,
        aspsp_name: str,
        country: str,
        redirect_url: str,
        state: str,
        valid_until: datetime,
    ) -> dict:
        return await self._chiama(
            "POST",
            "/auth",
            json={
                "access": {"valid_until": valid_until.isoformat()},
                "aspsp": {"name": aspsp_name, "country": country},
                "state": state,
                "redirect_url": redirect_url,
                "psu_type": "personal",
                "language": "it",
            },
        )

    async def create_session(self, code: str) -> dict:
        return await self._chiama("POST", "/sessions", json={"code": code}) or {}

    async def delete_session(self, session_id: str) -> None:
        await self._chiama("DELETE", f"/sessions/{session_id}")

    async def transactions(
        self, account_uid: str, date_from: date, psu: Optional[dict] = None
    ) -> list:
        """
        Tutti i movimenti da date_from, seguendo le pagine.

        psu sono le intestazioni che dicono alla banca che l'utente è
        presente (indirizzo IP e browser): senza, molte banche concedono
        solo quattro letture al giorno.
        """
        risultato: list = []
        chiave: Optional[str] = None
        for _ in range(MAX_PAGINE):
            params = {"date_from": date_from.isoformat()}
            if chiave:
                params["continuation_key"] = chiave
            dati = (
                await self._chiama(
                    "GET",
                    f"/accounts/{account_uid}/transactions",
                    params=params,
                    extra_headers=psu,
                )
                or {}
            )
            risultato.extend(dati.get("transactions") or [])
            chiave = dati.get("continuation_key")
            if not chiave:
                break
        return risultato


@dataclass
class RigaBanca:
    """Un movimento bancario tradotto nella forma che l'import si aspetta."""

    date: date
    amount: float
    merchant: str
    description: Optional[str] = None
    category_id: Optional[str] = None
    # Il codice con cui la banca identifica il movimento, se lo dà.
    riferimento: Optional[str] = None
    impronta: Optional[str] = None


def riga_da_transazione(t: dict) -> Optional[RigaBanca]:
    """
    Traduce un movimento di Enable Banking. None se va ignorato.

    I movimenti in attesa di contabilizzazione si saltano: quando vengono
    contabilizzati cambiano spesso data o descrizione, e l'import li
    vedrebbe come movimenti nuovi, creando un doppione.
    """
    if (t.get("status") or "BOOK").upper() != "BOOK":
        return None

    try:
        grezzo = Decimal(str((t.get("transaction_amount") or {}).get("amount")))
    except (InvalidOperation, TypeError):
        return None
    if grezzo == 0:
        return None

    indicatore = (t.get("credit_debit_indicator") or "").strip().upper()
    if indicatore.startswith("CR"):
        uscita = False
    elif indicatore.startswith("D"):
        # ISO 20022 scrive «DBIT», ma se ne trovano varianti: con un confronto
        # esatto su una sola sigla ogni spesa diventava un'entrata, perché la
        # banca manda l'importo sempre positivo. Ciò che non è un accredito e
        # comincia per D è un addebito.
        uscita = True
    else:
        # Qualche banca non indica il verso e lo mette nel segno.
        uscita = grezzo < 0

    giorno_testo = t.get("booking_date") or t.get("value_date") or t.get("transaction_date")
    try:
        giorno = date.fromisoformat(str(giorno_testo)[:10])
    except ValueError:
        return None

    controparte = ((t.get("creditor") if uscita else t.get("debtor")) or {}).get("name")
    controparte = (controparte or "").strip()
    causale = " ".join(
        s.strip() for s in (t.get("remittance_information") or []) if s and s.strip()
    )

    # Molte banche italiane non compilano la controparte e scrivono tutto
    # nella causale («PAGAMENTO POS ESSELUNGA …»): in quel caso l'esercente
    # è la causale stessa, così le regole sui nomi funzionano comunque.
    esercente = (controparte or causale or "Movimento bancario")[:255]
    descrizione = causale[:1000] if controparte and causale else None

    importo = float(abs(grezzo))
    riferimento = str(t.get("entry_reference") or t.get("transaction_id") or "").strip()
    return RigaBanca(
        date=giorno,
        amount=-importo if uscita else importo,
        merchant=esercente,
        description=descrizione,
        riferimento=riferimento or None,
    )
