"""
Lettura di un estratto conto: CSV, Excel o PDF.

Il lavoro si divide in due: qui si estrae quello che nel file c'è davvero
(una tabella, oppure del testo), e si prova a capirlo con delle regole.
Quello che le regole non riconoscono passa all'AI, in statement_ai.

Le regole vengono prima perché sono immediate, gratuite e non mandano
l'estratto conto di nessuno a un servizio esterno: per i formati ordinati
— quasi tutti i CSV e gli Excel delle banche — bastano.
"""
from __future__ import annotations

import csv
import io
import re
from dataclasses import dataclass, field
from datetime import date, datetime
from typing import Iterable, List, Optional, Sequence

import structlog

logger = structlog.get_logger()

# Oltre questa soglia il file non è un estratto conto: è un archivio, e
# leggerlo in memoria su un servizio piccolo lo farebbe cadere.
MAX_FILE_BYTES = 6 * 1024 * 1024
MAX_ROWS = 2000

# Testo del PDF passato all'AI: abbastanza per qualche mese di movimenti,
# non tanto da far costare una fortuna una singola richiesta.
MAX_PDF_CHARS = 24_000


class StatementError(Exception):
    """Il file non si riesce a leggere, con un motivo da mostrare."""


@dataclass
class ParsedFile:
    """Cosa si è riusciti a tirare fuori dal file."""

    kind: str  # 'csv', 'xlsx', 'pdf'
    headers: List[str] = field(default_factory=list)
    rows: List[List[str]] = field(default_factory=list)
    text: str = ""

    @property
    def has_table(self) -> bool:
        return bool(self.headers and self.rows)


@dataclass
class StatementRow:
    """Un movimento pronto per l'import. Negativo è un'uscita."""

    date: date
    amount: float
    merchant: str
    description: Optional[str] = None

    def as_dict(self) -> dict:
        return {
            "date": self.date.isoformat(),
            "amount": round(self.amount, 2),
            "merchant": self.merchant[:255],
            "description": (self.description or None),
        }


# =============================================================================
# VALORI
# =============================================================================

_MESI = {
    "gen": 1, "feb": 2, "mar": 3, "apr": 4, "mag": 5, "giu": 6,
    "lug": 7, "ago": 8, "set": 9, "sett": 9, "ott": 10, "nov": 11, "dic": 12,
    "jan": 1, "may": 5, "jun": 6, "jul": 7, "aug": 8, "sep": 9, "oct": 10, "dec": 12,
}

_DATA_ISO = re.compile(r"^(\d{4})-(\d{1,2})-(\d{1,2})")
_DATA_IT = re.compile(r"^(\d{1,2})[/.\-](\d{1,2})[/.\-](\d{2,4})")
_DATA_TESTO = re.compile(r"^(\d{1,2})[\s/-]+([a-zà-ù]{3,10})\.?[\s/-]+(\d{2,4})", re.I)


# Nelle date tutte cifre — «9/12/2026» — l'ordine non si vede dalla
# singola data: quella lì è il 9 dicembre in Italia e il 12 settembre
# negli Stati Uniti. Si decide leggendo tutto il file: basta una data con
# un numero maggiore di 12 in una delle due posizioni per sapere quale
# delle due è il giorno.
GIORNO_PRIMA = "gmA"   # 13/09/2026, l'uso italiano
MESE_PRIMA = "mgA"     # 9/13/2026, l'uso americano


def rileva_ordine(valori: Iterable[object]) -> str:
    """Guarda tutte le date del file e decide se il giorno viene prima."""
    giorno_prima = mese_prima = 0
    for valore in valori:
        if isinstance(valore, (date, datetime)):
            continue
        m = _DATA_IT.match(str(valore or "").strip())
        if not m:
            continue
        primo, secondo = int(m[1]), int(m[2])
        if primo > 12 and secondo <= 12:
            giorno_prima += 1
        elif secondo > 12 and primo <= 12:
            mese_prima += 1
    # In caso di pareggio vince l'uso italiano: è la banca di chi usa Savy.
    return MESE_PRIMA if mese_prima > giorno_prima else GIORNO_PRIMA


def parse_date(value: object, ordine: str = GIORNO_PRIMA) -> Optional[date]:
    """«2026-09-13», «13/09/2026», «13.09.26», «13 set 2026»."""
    if isinstance(value, datetime):
        return value.date()
    if isinstance(value, date):
        return value

    testo = str(value or "").strip()
    if not testo:
        return None

    def costruisci(anno: int, mese: int, giorno: int) -> Optional[date]:
        if anno < 100:
            anno += 2000
        try:
            return date(anno, mese, giorno)
        except ValueError:
            return None

    m = _DATA_ISO.match(testo)
    if m:
        return costruisci(int(m[1]), int(m[2]), int(m[3]))
    m = _DATA_IT.match(testo)
    if m:
        primo, secondo = int(m[1]), int(m[2])
        if ordine == MESE_PRIMA:
            giorno, mese = secondo, primo
        else:
            giorno, mese = primo, secondo
        # Un ordine sbagliato non deve far sparire la riga: se il mese non
        # esiste, l'altra lettura è l'unica possibile.
        letta = costruisci(int(m[3]), mese, giorno)
        if letta is None:
            letta = costruisci(int(m[3]), giorno, mese)
        return letta
    m = _DATA_TESTO.match(testo)
    if m:
        mese = _MESI.get(m[2][:4].lower()) or _MESI.get(m[2][:3].lower())
        if mese:
            return costruisci(int(m[3]), mese, int(m[1]))
    return None


def parse_amount(value: object) -> Optional[float]:
    """«-1.234,56», «1234.56», «(12,50)», «12,50-», «€ 3,00»."""
    if isinstance(value, (int, float)) and not isinstance(value, bool):
        return float(value)

    testo = str(value or "").strip()
    for simbolo in ("€", "EUR", "eur"):
        testo = testo.replace(simbolo, "")
    testo = testo.strip()
    if not testo:
        return None

    negativo = False
    if testo.startswith("(") and testo.endswith(")"):
        negativo, testo = True, testo[1:-1]
    if testo.endswith("-"):
        negativo, testo = True, testo[:-1]
    if testo[:1] in ("-", "−"):
        negativo, testo = True, testo[1:]
    elif testo.startswith("+"):
        testo = testo[1:]
    testo = testo.replace(" ", "").replace(" ", "")
    if not testo:
        return None

    ultima_virgola = testo.rfind(",")
    ultimo_punto = testo.rfind(".")
    if ultima_virgola >= 0 and ultimo_punto >= 0:
        # L'ultimo dei due è il separatore dei decimali.
        if ultima_virgola > ultimo_punto:
            testo = testo.replace(".", "").replace(",", ".")
        else:
            testo = testo.replace(",", "")
    elif ultima_virgola >= 0:
        testo = testo.replace(",", ".")
    elif ultimo_punto >= 0:
        # Un punto solo con tre cifre dopo è quasi certamente un migliaio.
        if len(testo) - ultimo_punto - 1 == 3 and testo.find(".") == ultimo_punto:
            testo = testo.replace(".", "")

    try:
        valore = float(testo)
    except ValueError:
        return None
    return -valore if negativo else valore


def pulisci(testo: object) -> str:
    return re.sub(r"\s+", " ", str(testo or "")).strip()


# =============================================================================
# ESTRAZIONE
# =============================================================================

def parse_file(filename: str, data: bytes) -> ParsedFile:
    """Riconosce il formato dal nome e ne estrae tabella o testo."""
    if len(data) > MAX_FILE_BYTES:
        raise StatementError(
            f"Il file supera i {MAX_FILE_BYTES // (1024 * 1024)} MB. "
            "Esporta un periodo più breve."
        )
    if not data:
        raise StatementError("Il file è vuoto.")

    nome = (filename or "").lower()
    if nome.endswith((".xlsx", ".xlsm")):
        return _parse_xlsx(data)
    if nome.endswith(".xls"):
        raise StatementError(
            "Il formato .xls è troppo vecchio: riapri il file e salvalo come "
            "«.xlsx», oppure esporta in CSV."
        )
    if nome.endswith(".pdf"):
        return _parse_pdf(data)
    return _parse_csv(data)


def _decodifica(data: bytes) -> str:
    for codifica in ("utf-8-sig", "utf-8", "cp1252", "latin-1"):
        try:
            return data.decode(codifica)
        except UnicodeDecodeError:
            continue
    return data.decode("latin-1", errors="replace")


def _parse_csv(data: bytes) -> ParsedFile:
    testo = _decodifica(data)
    righe_grezze = [r for r in testo.splitlines() if r.strip()]
    if not righe_grezze:
        raise StatementError("Il file è vuoto.")

    delimitatore = _rileva_delimitatore(righe_grezze[:20])
    tabella = [
        [pulisci(c) for c in riga]
        for riga in csv.reader(righe_grezze, delimiter=delimitatore)
    ]
    headers, rows = _separa_intestazione(tabella)
    if not rows:
        raise StatementError(
            "Non ho trovato movimenti nel file: sembra un CSV senza righe."
        )
    return ParsedFile(kind="csv", headers=headers, rows=rows)


def _rileva_delimitatore(righe: Sequence[str]) -> str:
    migliore, punteggio = ";", -1
    for sep in (";", ",", "\t", "|"):
        conteggi = [len(r.split(sep)) for r in righe]
        massimo = max(conteggi)
        coerenti = sum(1 for c in conteggi if c == massimo and c > 1)
        if coerenti > punteggio:
            migliore, punteggio = sep, coerenti
    return migliore


def _blocco_piu_lungo(bandiere: Sequence[bool]) -> tuple[int, int]:
    """Inizio e lunghezza della sequenza di «vero» più lunga."""
    migliore_inizio = migliore_lunghezza = 0
    inizio = None
    for i, b in enumerate(list(bandiere) + [False]):
        if b and inizio is None:
            inizio = i
        elif not b and inizio is not None:
            if i - inizio > migliore_lunghezza:
                migliore_inizio, migliore_lunghezza = inizio, i - inizio
            inizio = None
    return migliore_inizio, migliore_lunghezza


def _separa_intestazione(tabella: List[List[str]]) -> tuple[List[str], List[List[str]]]:
    """
    Trova dove comincia davvero la tabella dei movimenti.

    Le banche mettono sopra un preambolo — intestatario, IBAN, periodo —
    che non va importato. I movimenti si riconoscono da soli: sono il
    blocco più lungo di righe consecutive che contengono una data. Sopra
    quel blocco c'è l'intestazione, se c'è.
    """
    if not tabella:
        return [], []

    con_data = [any(parse_date(c) for c in riga) for riga in tabella]
    primo_dato, lunghezza = _blocco_piu_lungo(con_data)

    if lunghezza == 0:
        # Nessuna data da nessuna parte: si torna alla prima riga larga,
        # e sarà l'AI a dire se il file contiene qualcosa.
        larghezza_max = max(len(r) for r in tabella)
        primo_dato = next(
            (i + 1 for i, r in enumerate(tabella) if len(r) >= max(3, larghezza_max - 1)),
            1,
        )

    if primo_dato > 0:
        headers = [pulisci(c) for c in tabella[primo_dato - 1]]
    else:
        # I movimenti cominciano alla prima riga: l'intestazione non c'è.
        headers = [f"col{i + 1}" for i in range(len(tabella[0]))]

    larghezza = max(len(headers), len(tabella[primo_dato]) if lunghezza else 0)
    headers = headers + [""] * (larghezza - len(headers))
    rows: List[List[str]] = []
    for riga in tabella[primo_dato:]:
        if not any(pulisci(c) for c in riga):
            continue
        if len(riga) < larghezza - 1:
            continue
        rows.append([pulisci(riga[i]) if i < len(riga) else "" for i in range(larghezza)])
        if len(rows) >= MAX_ROWS:
            break
    return headers, rows


def _parse_xlsx(data: bytes) -> ParsedFile:
    try:
        from openpyxl import load_workbook
    except ImportError:  # pragma: no cover - dipendenza dichiarata
        raise StatementError("Il supporto Excel non è disponibile su questo server.")

    try:
        # read_only: un foglio grande non deve finire tutto in memoria.
        wb = load_workbook(io.BytesIO(data), data_only=True, read_only=True)
    except Exception:
        raise StatementError(
            "Non riesco ad aprire il file Excel. Se l'hai scaricato dalla "
            "banca, prova a riaprirlo e salvarlo di nuovo, oppure esporta in CSV."
        )

    try:
        foglio = wb[wb.sheetnames[0]]
        tabella: List[List[str]] = []
        for riga in foglio.iter_rows(values_only=True):
            celle = [_cella(v) for v in riga]
            while celle and not celle[-1]:
                celle.pop()
            if celle:
                tabella.append(celle)
            if len(tabella) > MAX_ROWS + 50:
                break
    finally:
        wb.close()

    headers, rows = _separa_intestazione(tabella)
    if not rows:
        raise StatementError("Il foglio Excel non contiene movimenti leggibili.")
    return ParsedFile(kind="xlsx", headers=headers, rows=rows)


def _cella(valore: object) -> str:
    """Il valore come stringa, mantenendo date e numeri interpretabili."""
    if valore is None:
        return ""
    if isinstance(valore, datetime):
        return valore.date().isoformat()
    if isinstance(valore, date):
        return valore.isoformat()
    if isinstance(valore, bool):
        return ""
    if isinstance(valore, (int, float)):
        return repr(valore)
    return pulisci(valore)


def _parse_pdf(data: bytes) -> ParsedFile:
    try:
        from pypdf import PdfReader
    except ImportError:  # pragma: no cover - dipendenza dichiarata
        raise StatementError("Il supporto PDF non è disponibile su questo server.")

    try:
        lettore = PdfReader(io.BytesIO(data))
        if lettore.is_encrypted:
            try:
                lettore.decrypt("")
            except Exception:
                raise StatementError(
                    "Il PDF è protetto da password: toglila e riprova."
                )
        pagine = [p.extract_text() or "" for p in lettore.pages]
    except StatementError:
        raise
    except Exception:
        raise StatementError("Non riesco ad aprire il PDF.")

    testo = "\n".join(pagine).strip()
    if not testo:
        raise StatementError(
            "Questo PDF non contiene testo: è la scansione di un foglio. "
            "Scarica dalla banca la versione CSV o Excel."
        )
    return ParsedFile(kind="pdf", text=testo[:MAX_PDF_CHARS])


# =============================================================================
# TABELLE: RICONOSCIMENTO DELLE COLONNE
# =============================================================================

@dataclass
class Mapping:
    """Quali colonne contengono cosa."""

    date: int
    merchant: int
    amount: Optional[int] = None
    debit: Optional[int] = None
    credit: Optional[int] = None
    description: Optional[int] = None

    def as_dict(self) -> dict:
        return {
            "date": self.date,
            "merchant": self.merchant,
            "amount": self.amount,
            "debit": self.debit,
            "credit": self.credit,
            "description": self.description,
        }


_CHIAVI_DATA = ("data valuta", "data contabile", "data operazione", "data", "date")
_CHIAVI_DARE = ("dare", "uscite", "uscita", "addebit", "debit", "pagamenti")
_CHIAVI_AVERE = ("avere", "entrate", "entrata", "accredit", "credit", "versament")
_CHIAVI_IMPORTO = ("importo", "amount", "ammontare", "valore")
_CHIAVI_DESCRIZIONE = (
    "descrizione", "causale", "beneficiario", "esercente", "controparte",
    "description", "merchant", "payee", "dettagli", "operazione",
)
_CHIAVI_NOTE = ("note", "memo", "dettaglio operazione", "riferimento")


def guess_mapping(parsed: ParsedFile) -> Optional[Mapping]:
    """Indovina le colonne dai nomi delle intestazioni."""
    if not parsed.has_table:
        return None

    def trova(chiavi: Iterable[str], escludi: Sequence[int] = ()) -> int:
        for i, testata in enumerate(parsed.headers):
            if i in escludi:
                continue
            minuscola = testata.lower()
            if any(k in minuscola for k in chiavi):
                return i
        return -1

    data = trova(_CHIAVI_DATA)
    dare = trova(_CHIAVI_DARE)
    avere = trova(_CHIAVI_AVERE)
    importo = trova(_CHIAVI_IMPORTO, escludi=[dare, avere])
    merchant = trova(_CHIAVI_DESCRIZIONE)
    note = trova(_CHIAVI_NOTE, escludi=[merchant])

    if data < 0 or merchant < 0 or (importo < 0 and dare < 0):
        return _mappa_dal_contenuto(parsed)
    return Mapping(
        date=data,
        merchant=merchant,
        amount=importo if importo >= 0 else None,
        debit=None if importo >= 0 else (dare if dare >= 0 else None),
        credit=None if importo >= 0 else (avere if avere >= 0 else None),
        description=note if note >= 0 else None,
    )


def _mappa_dal_contenuto(parsed: ParsedFile) -> Optional[Mapping]:
    """
    Riconosce le colonne guardando cosa contengono, non come si chiamano.

    Serve ai file le cui intestazioni non somigliano a niente di noto —
    un'altra lingua, un nome di fantasia, o nessuna intestazione affatto.
    Una colonna di date resta una colonna di date comunque la si chiami.
    """
    if not parsed.has_table:
        return None

    campione = parsed.rows[:80]
    if not campione:
        return None
    larghezza = len(parsed.headers)

    date_per_colonna: List[int] = []
    importi_per_colonna: List[int] = []
    lettere_per_colonna: List[int] = []
    for i in range(larghezza):
        valori = [riga[i] for riga in campione if i < len(riga)]
        date_per_colonna.append(sum(1 for v in valori if parse_date(v)))
        # Un importo ha i decimali o il segno: senza, è un numero di conto.
        importi_per_colonna.append(
            sum(
                1
                for v in valori
                if parse_amount(v) is not None
                and re.search(r'[,.]\d{2}\s*[-)]?$|^[-−+(]', v.strip())
            )
        )
        lettere_per_colonna.append(
            sum(len(re.findall(r"[A-Za-zÀ-ÿ]", v)) for v in valori)
        )

    soglia = max(1, int(len(campione) * 0.6))

    data = max(range(larghezza), key=lambda i: date_per_colonna[i])
    if date_per_colonna[data] < soglia:
        return None

    # A parità, l'importo è la colonna più a destra: il saldo progressivo,
    # quando c'è, sta prima della colonna dell'importo solo di rado.
    candidati = [i for i in range(larghezza) if i != data]
    importo = max(candidati, key=lambda i: (importi_per_colonna[i], i))
    if importi_per_colonna[importo] < soglia:
        return None

    testuali = [i for i in candidati if i != importo]
    if not testuali:
        return None
    merchant = max(testuali, key=lambda i: lettere_per_colonna[i])
    if lettere_per_colonna[merchant] == 0:
        return None

    logger.info(
        "statement_mapping_dal_contenuto",
        data=data,
        importo=importo,
        merchant=merchant,
    )
    return Mapping(date=data, merchant=merchant, amount=importo)


def apply_mapping(
    parsed: ParsedFile, mapping: Mapping
) -> tuple[List[StatementRow], List[str]]:
    """Traduce la tabella in movimenti; le righe illeggibili tornano a parte."""
    righe: List[StatementRow] = []
    scarti: List[str] = []

    def colonna(riga: Sequence[str], i: Optional[int]) -> str:
        if i is None or i < 0 or i >= len(riga):
            return ""
        return riga[i]

    ordine = rileva_ordine(colonna(r, mapping.date) for r in parsed.rows)

    for riga in parsed.rows:
        def cella(i: Optional[int]) -> str:
            return colonna(riga, i)

        giorno = parse_date(cella(mapping.date), ordine)
        if giorno is None:
            testo = cella(mapping.date)
            # Una riga di totali in fondo non è un errore da segnalare.
            if testo:
                scarti.append(f"data non riconosciuta: «{testo}»")
            continue

        if mapping.amount is not None:
            importo = parse_amount(cella(mapping.amount))
        else:
            dare = parse_amount(cella(mapping.debit)) or 0.0
            avere = parse_amount(cella(mapping.credit)) or 0.0
            importo = abs(avere) - abs(dare)

        if importo is None:
            scarti.append(f"importo non riconosciuto il {giorno.isoformat()}")
            continue
        if importo == 0:
            continue

        esercente = cella(mapping.merchant)
        if not esercente:
            scarti.append(f"descrizione vuota il {giorno.isoformat()}")
            continue

        nota = cella(mapping.description)
        righe.append(
            StatementRow(
                date=giorno,
                amount=importo,
                merchant=esercente,
                description=nota or None,
            )
        )
        if len(righe) >= MAX_ROWS:
            break

    return righe, scarti


# =============================================================================
# PDF SENZA AI: UNA RIGA, UNA DATA, UN IMPORTO
# =============================================================================

_RIGA_PDF = re.compile(
    r"^(?P<data>\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}|\d{4}-\d{1,2}-\d{1,2})"
    r"(?P<resto>.+)$"
)
_IMPORTO_PDF = re.compile(r"[-−+(]?\s?\d{1,3}(?:[.\s]\d{3})*[,.]\d{2}\s?[-)]?")


def sdoppia(testo: str) -> str:
    """
    Toglie la ripetizione iniziale tipica dei PDF.

    Quando una tabella diventa testo, colonne vicine finiscono attaccate:
    «Gelateria Della PalmaGelateria Della Palma Roma» è la stessa
    descrizione due volte. Si tiene la prima e si prosegue da dove finisce
    la seconda.
    """
    for taglio in range(len(testo) // 2, 7, -1):
        if testo[:taglio].lower() == testo[taglio : taglio * 2].lower():
            if " " in testo[:taglio]:
                return pulisci(testo[:taglio] + " " + testo[taglio * 2 :])
    return testo


# Gli estratti conto delle carte attaccano al nome del negozio la data e
# l'ora dell'operazione: «Super Elite 5 Roma 12/09 1303». Da lì in poi non
# è più il nome, è il dettaglio contabile.
_CODA_TECNICA = re.compile(r"\s\d{1,2}[/.\-]\d{1,2}\s+\d{3,4}")


def _nome_e_nota(descrizione: str) -> tuple[str, Optional[str]]:
    """Separa il nome dell'esercente dal resto della riga."""
    m = _CODA_TECNICA.search(descrizione)
    if not m or m.start() < 4:
        return descrizione, None
    return pulisci(descrizione[: m.start()]), descrizione


def rows_from_text(testo: str) -> tuple[List[StatementRow], List[str]]:
    """
    Legge i movimenti da testo libero, riga per riga.

    Serve ai PDF quando non c'è una chiave AI: cerca le righe che iniziano
    con una data e finiscono con un importo. Non copre tutti i tracciati,
    ma i PDF più comuni sono fatti così.
    """
    righe: List[StatementRow] = []
    scarti: List[str] = []

    linee = [pulisci(l) for l in testo.splitlines()]
    inizi = [m.group("data") for m in filter(None, map(_RIGA_PDF.match, linee))]
    ordine = rileva_ordine(inizi)

    for linea in linee:
        if not linea:
            continue
        m = _RIGA_PDF.match(linea)
        if not m:
            continue
        giorno = parse_date(m.group("data"), ordine)
        if giorno is None:
            continue

        resto = m.group("resto")
        importi = list(_IMPORTO_PDF.finditer(resto))
        if not importi:
            continue

        # L'ultimo numero della riga è di solito il saldo progressivo: se ce
        # ne sono due, il movimento è il penultimo.
        scelto = importi[-2] if len(importi) >= 2 else importi[-1]
        importo = parse_amount(scelto.group())
        if importo is None or importo == 0:
            continue

        descrizione = pulisci(resto[: scelto.start()])
        # Una seconda data all'inizio (valuta) non fa parte della descrizione.
        descrizione = re.sub(
            r"^\d{1,2}[/.\-]\d{1,2}[/.\-]\d{2,4}\s*", "", descrizione
        )
        descrizione = sdoppia(descrizione)
        if not descrizione:
            scarti.append(f"riga senza descrizione il {giorno.isoformat()}")
            continue

        nome, nota = _nome_e_nota(descrizione)
        righe.append(
            StatementRow(
                date=giorno, amount=importo, merchant=nome, description=nota
            )
        )
        if len(righe) >= MAX_ROWS:
            break

    return righe, scarti
