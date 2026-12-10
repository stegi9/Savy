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
import re
import time
from dataclasses import dataclass, field
from datetime import date, datetime, timedelta
from decimal import Decimal, InvalidOperation
from typing import Any, Optional

import httpx
import jwt
import structlog
from cryptography.hazmat.primitives.serialization import load_pem_private_key
from fastapi import Header, HTTPException

from config import settings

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
            "Enable Banking, «Link accounts»)."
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
                "access": {
                    "valid_until": valid_until.isoformat(),
                    # Senza, le banche che passano da CBI Globe (e Swedbank,
                    # LHV, Citadele, Artea) fanno autenticare l'utente una
                    # volta in più per concedere i movimenti oltre i 90
                    # giorni, che Savy non chiede mai: la prima lettura
                    # parte al massimo da 90 giorni prima.
                    "transactions_extended_history": False,
                },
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
    ) -> tuple[list, bool]:
        """
        Tutti i movimenti da date_from, seguendo le pagine, e se sono
        davvero tutti: False quando la lettura si è fermata a MAX_PAGINE.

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
                return risultato, True
        return risultato, False

    async def balances(self, account_uid: str, psu: Optional[dict] = None) -> list:
        """I saldi che la banca dichiara per un conto, di tutti i tipi."""
        dati = await self._chiama(
            "GET", f"/accounts/{account_uid}/balances", extra_headers=psu
        )
        return (dati or {}).get("balances") or []


# Quale saldo usare, dal più adatto. Savy importa solo i movimenti
# contabilizzati, quindi serve il saldo contabile: quello «disponibile»
# (ITAV, CLAV) toglie le spese ancora in sospeso, che in Savy non ci sono,
# e su molti conti aggiunge il fido, che non sono soldi dell'utente.
# ITBD è il contabile di adesso, CLBD quello di fine giornata di ieri: il
# primo è più fresco. XPCD, il previsto, comprende i sospesi e viene solo se
# la banca non dà altro.
TIPI_SALDO = ("ITBD", "CLBD", "XPCD", "ITAV", "CLAV")


def saldo_contabile(saldi: list) -> Optional[Decimal]:
    """
    Il saldo contabile fra quelli che la banca ha dato, o None.

    Il segno è quello della banca: nello standard, negativo significa
    debito. Quando una banca lo rovescia — succede con qualche carta di
    credito — l'utente spegne il saldo della banca su quel conto.
    """
    per_tipo = {}
    for voce in saldi:
        if not isinstance(voce, dict):
            continue
        tipo = str(voce.get("balance_type") or "").upper()
        importo = (voce.get("balance_amount") or {}).get("amount")
        try:
            valore = Decimal(str(importo))
        except (InvalidOperation, TypeError):
            continue
        if not valore.is_finite():
            continue
        per_tipo.setdefault(tipo, valore)

    for tipo in TIPI_SALDO:
        if tipo in per_tipo:
            return per_tipo[tipo]
    # Un tipo sconosciuto è meglio di niente solo se è l'unico: fra più
    # voci sconosciute non c'è modo di sapere quale sia il saldo.
    return next(iter(per_tipo.values())) if len(per_tipo) == 1 else None


def saldo_disponibile(saldi: list) -> Optional[Decimal]:
    """
    Il saldo disponibile, se la banca lo dà.

    Savy non lo usa, ma è quello che molte app delle banche mostrano per
    primo: serve a spiegare all'utente perché i due numeri non coincidono.
    """
    for tipo in ("ITAV", "CLAV"):
        for voce in saldi:
            if not isinstance(voce, dict):
                continue
            if str(voce.get("balance_type") or "").upper() != tipo:
                continue
            try:
                valore = Decimal(str((voce.get("balance_amount") or {}).get("amount")))
            except (InvalidOperation, TypeError):
                continue
            if valore.is_finite():
                return valore
    return None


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
    # Il giorno in cui la banca l'ha contabilizzato, che può venire
    # settimane dopo `date`, il giorno dell'operazione.
    data_contabile: Optional[date] = None
    # Le impronte che lo stesso movimento aveva quando la data era quella
    # di contabilizzazione: servono a riconoscerlo invece di raddoppiarlo.
    impronte_precedenti: list = field(default_factory=list)
    # Il movimento così come l'ha mandato la banca, tutti i campi: si
    # conserva, così si vede sempre cosa ha scritto davvero.
    dati_banca: Optional[dict] = None


# Un pagamento con carta contabilizzato più di due mesi dopo non esiste: una
# data più vecchia nella causale è di qualcos'altro (una rata, un periodo).
MAX_RITARDO_GIORNI = 62
# 12/08/2026, 12.08.26, 12-08: non preceduta né seguita da altre cifre, e
# non un importo come 12.50 o 1.234,56.
DATA_NEL_TESTO = re.compile(
    r"(?<![\d/.\-])(\d{1,2})[/.\-](\d{1,2})(?:[/.\-](\d{4}|\d{2}))?(?![\d/\-]|[.,]\d)"
)
# Parole che, subito prima di una data, dicono che non è quella della spesa:
# la fattura pagata, una scadenza, un riferimento, un orario.
DATA_DI_ALTRO = re.compile(r"FATT|\bFT\b|SCAD|\bRIF|\bORE\b", re.IGNORECASE)


def data_nella_causale(
    testo: Optional[str], contabile: date, dal: Optional[date] = None
) -> Optional[date]:
    """
    Il giorno dell'operazione scritto nella causale, se c'è.

    Le banche italiane contabilizzano i pagamenti con carta anche settimane
    dopo e il giorno vero lo scrivono solo lì («PAGAMENTO POS DEL 12/08/2026»).
    Vale solo una data fra i due mesi prima della contabilizzazione e la
    contabilizzazione stessa, e non prima di `dal`: un movimento spostato
    prima del giorno da cui Savy tiene i movimenti sparirebbe.
    """
    if not testo:
        return None
    for trovata in DATA_NEL_TESTO.finditer(testo):
        if DATA_DI_ALTRO.search(testo[max(0, trovata.start() - 15):trovata.start()]):
            continue
        giorno, mese, anno_scritto = trovata.groups()
        anno = contabile.year
        if anno_scritto:
            anno = int(anno_scritto) + (2000 if len(anno_scritto) == 2 else 0)
        try:
            candidata = date(anno, int(mese), int(giorno))
            # Senza anno, il 28/12 letto il 5 gennaio è dell'anno prima.
            if not anno_scritto and candidata > contabile:
                candidata = date(anno - 1, int(mese), int(giorno))
        except ValueError:
            continue
        if not contabile - timedelta(days=MAX_RITARDO_GIORNI) <= candidata <= contabile:
            continue
        if dal is not None and candidata < dal:
            continue
        return candidata
    return None


def _giorno(testo) -> Optional[date]:
    try:
        return date.fromisoformat(str(testo)[:10]) if testo else None
    except ValueError:
        return None


def _nome_di(parte) -> str:
    return str((parte or {}).get("name") or "").strip() if isinstance(parte, dict) else ""


def _conto_di(conto) -> str:
    """L'IBAN o l'identificativo di un conto, come la banca lo scrive."""
    if not isinstance(conto, dict):
        return ""
    altro = conto.get("other")
    return str(
        conto.get("iban")
        or conto.get("bban")
        or (altro.get("identification") if isinstance(altro, dict) else "")
        or ""
    ).strip()


# Campi che non descrivono il movimento: date, importi, stato, codici
# interni. Restano fuori dalla raccolta di tutti gli altri testi.
_CAMPI_NON_DESCRITTIVI = {
    "booking_date", "value_date", "transaction_date", "status",
    "credit_debit_indicator", "currency", "amount", "entry_reference",
    "transaction_id", "merchant_category_code", "transaction_amount",
    "balance_after_transaction", "exchange_rate", "code", "sub_code",
    "bic_fi", "clearing_system_member_id", "scheme_name", "issuer",
}


def _altri_testi(valore, chiave: str = ""):
    """Tutti i testi dentro un campo, a qualunque profondità."""
    if chiave in _CAMPI_NON_DESCRITTIVI or chiave.endswith("_date"):
        return
    if isinstance(valore, dict):
        for k, v in valore.items():
            yield from _altri_testi(v, str(k))
    elif isinstance(valore, list):
        for v in valore:
            yield from _altri_testi(v, chiave)
    elif isinstance(valore, str) and re.search(r"[A-Za-zÀ-ÿ]", valore):
        # Solo testi con lettere: un numero da solo è un codice, non una
        # descrizione.
        yield valore


def descrizione_completa(t: dict, causale: str, uscita: bool) -> Optional[str]:
    """
    Tutto il testo che la banca scrive sul movimento, per intero.

    Il nome resta corto (la controparte, o la causale tagliata a 255
    caratteri). Qui va tutto il resto, nell'ordine: la causale completa, la
    controparte, il beneficiario o l'ordinante effettivo, l'IBAN della
    controparte, la nota, il tipo di operazione e il riferimento. Ogni pezzo
    solo se la banca lo dà e non è già scritto in quelli prima.

    Per un bonifico molte banche scrivono nella causale solo «BONIFICO
    DISPOSTO A» e mettono il beneficiario, se lo mettono, in un campo a
    parte: senza questi campi la descrizione si fermava lì.

    Dopo questi, ogni altro testo presente nel movimento, in qualunque
    campo: così non resta fuori niente che la banca scriva in un campo che
    Savy non conosce. Restano fuori date, importi, codici e la parte
    dell'utente (il suo nome e il suo IBAN), che non dicono niente del
    movimento.
    """
    if uscita:
        controparte, effettivo = t.get("creditor"), t.get("ultimate_creditor")
        conto = t.get("creditor_account")
        propria = "debtor"
    else:
        controparte, effettivo = t.get("debtor"), t.get("ultimate_debtor")
        conto = t.get("debtor_account")
        propria = "creditor"
    codice = t.get("bank_transaction_code")
    iban = _conto_di(conto)
    riferimento = str(t.get("reference_number") or "").strip()

    parti: list[str] = []
    for testo in (
        causale,
        _nome_di(controparte),
        _nome_di(effettivo),
        f"IBAN {iban}" if iban else "",
        t.get("note"),
        codice.get("description") if isinstance(codice, dict) else None,
        f"Rif. {riferimento}" if riferimento else "",
        *(
            testo
            for chiave, valore in t.items()
            # La parte dell'utente: il suo nome, il suo conto, la sua banca.
            if not str(chiave).startswith(propria)
            and not str(chiave).startswith(f"ultimate_{propria}")
            for testo in _altri_testi(valore, str(chiave))
        ),
    ):
        testo = " ".join(str(testo or "").split())
        if testo and not any(testo.lower() in p.lower() for p in parti):
            parti.append(testo)
    return " · ".join(parti) or None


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

    contabile = _giorno(
        t.get("booking_date") or t.get("value_date") or t.get("transaction_date")
    )
    if contabile is None:
        return None

    controparte = ((t.get("creditor") if uscita else t.get("debtor")) or {}).get("name")
    controparte = (controparte or "").strip()
    righe_causale = t.get("remittance_information") or []
    if not isinstance(righe_causale, list):
        # Qualche banca la manda come testo unico invece che a righe.
        righe_causale = [righe_causale]
    causale = " ".join(
        str(s).strip() for s in righe_causale if s is not None and str(s).strip()
    )

    # Il movimento conta il giorno in cui è stato fatto, non quello in cui la
    # banca l'ha contabilizzato: la data dell'operazione se la banca la dà,
    # altrimenti quella scritta nella causale.
    giorno = _giorno(t.get("transaction_date"))
    if giorno is None or giorno < settings.movimenti_dal:
        giorno = data_nella_causale(causale, contabile, settings.movimenti_dal) or contabile

    # Molte banche italiane non compilano la controparte e scrivono tutto
    # nella causale («PAGAMENTO POS ESSELUNGA …»): in quel caso l'esercente
    # è la causale stessa, così le regole sui nomi funzionano comunque.
    esercente = (controparte or causale or "Movimento bancario")[:255]
    descrizione = descrizione_completa(t, causale, uscita)

    importo = float(abs(grezzo))
    riferimento = str(t.get("entry_reference") or t.get("transaction_id") or "").strip()
    return RigaBanca(
        date=giorno,
        amount=-importo if uscita else importo,
        merchant=esercente,
        description=descrizione,
        riferimento=riferimento or None,
        data_contabile=contabile,
        dati_banca=t,
    )
