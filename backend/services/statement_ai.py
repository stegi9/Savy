"""
L'AI al servizio dell'import: capire il file e categorizzare i movimenti.

L'ordine è sempre lo stesso: prima quello che si può decidere da soli —
le intestazioni riconoscibili, le regole dell'utente, le parole chiave —
e solo per il resto si chiede al modello. Costa meno, è più veloce, e
quello che resta sul dispositivo di ciascuno è di più.

Ogni funzione qui dentro non solleva se l'AI fallisce: restituisce quello
che ha, perché un import a metà è meglio di una schermata di errore.
"""
from __future__ import annotations

import json
from typing import Any, Dict, List, Optional, Sequence

import structlog

from services.ai.client import AiError, chat_json
from services.ai.credentials import AiCredentials
from services.llm_service import (
    GUIDA_CATEGORIZZAZIONE,
    blocco_esempi,
    categorize_by_rules,
)
from services.statement_parser import (
    Mapping,
    ParsedFile,
    StatementRow,
    parse_amount,
    parse_date,
    pulisci,
)

logger = structlog.get_logger()

# Righe per singola chiamata di categorizzazione. Più alto costa meno ma
# aumenta la probabilità che il modello sbagli il formato della risposta.
LOTTO = 40

# Oltre questo numero di lotti si smette di chiedere: il resto resta da
# categorizzare, e l'utente non si ritrova un conto salato per un import.
MAX_LOTTI = 6


async def ai_guess_mapping(
    parsed: ParsedFile, credentials: AiCredentials
) -> Optional[Mapping]:
    """
    Chiede al modello quali colonne siano data, descrizione e importo.

    Si mandano solo le intestazioni e tre righe di esempio: al modello
    serve la forma del file, non tutto l'estratto conto.
    """
    if not parsed.has_table:
        return None

    colonne = "\n".join(
        f"{i}: {testata or '(senza nome)'} — esempi: "
        + " | ".join(
            pulisci(r[i])[:40] for r in parsed.rows[:3] if i < len(r)
        )
        for i, testata in enumerate(parsed.headers)
    )

    sistema = """Riconosci la struttura di un estratto conto bancario.
Ricevi le colonne di una tabella con qualche valore di esempio e devi dire
quale colonna contiene cosa, indicandone il numero.

Rispondi esclusivamente con un oggetto JSON:
{"date": n, "merchant": n, "amount": n oppure null, "debit": n oppure null,
 "credit": n oppure null, "description": n oppure null}

- date: la data dell'operazione (se ci sono data contabile e data valuta, scegli la contabile)
- merchant: la descrizione dell'operazione o il nome dell'esercente
- amount: la colonna unica con l'importo, se le uscite sono negative
- debit/credit: le due colonne separate di uscite ed entrate, se non c'è una colonna unica
- description: eventuali note aggiuntive, altrimenti null

Usa amount oppure debit/credit, mai entrambi."""

    try:
        risposta = await chat_json(
            credentials,
            sistema,
            f"Colonne:\n{colonne}",
            max_tokens=200,
            temperature=0.0,
        )
    except AiError as e:
        logger.warning("import_ai_mapping_failed", error=str(e))
        return None

    def indice(chiave: str) -> Optional[int]:
        valore = risposta.get(chiave)
        if isinstance(valore, bool) or valore is None:
            return None
        try:
            i = int(valore)
        except (TypeError, ValueError):
            return None
        return i if 0 <= i < len(parsed.headers) else None

    data, merchant = indice("date"), indice("merchant")
    importo, dare = indice("amount"), indice("debit")
    if data is None or merchant is None or (importo is None and dare is None):
        return None

    return Mapping(
        date=data,
        merchant=merchant,
        amount=importo,
        debit=None if importo is not None else dare,
        credit=None if importo is not None else indice("credit"),
        description=indice("description"),
    )


async def ai_rows_from_text(
    testo: str, credentials: AiCredentials
) -> tuple[List[StatementRow], List[str]]:
    """
    Estrae i movimenti dal testo di un PDF.

    È il caso in cui l'AI serve davvero: un PDF non ha colonne, ha
    un'impaginazione, e ogni banca la fa a modo suo.
    """
    sistema = """Estrai i movimenti da un estratto conto bancario in formato testo.

Rispondi esclusivamente con un oggetto JSON:
{"movimenti": [{"date": "AAAA-MM-GG", "amount": -12.34, "merchant": "descrizione"}]}

Regole:
- amount negativo per le uscite (pagamenti, prelievi, addebiti), positivo per le entrate
- merchant: la descrizione dell'operazione, ripulita dai codici di riferimento
- ignora saldi, totali, intestazioni di pagina e righe riassuntive
- se una riga riporta sia l'importo sia il saldo progressivo, prendi l'importo
- non inventare movimenti: se il testo non ne contiene, rispondi con una lista vuota"""

    righe: List[StatementRow] = []
    scarti: List[str] = []

    # Il testo si manda a blocchi: un PDF di più pagine supera in fretta la
    # finestra di un modello economico.
    blocchi = _spezza(testo, 6000, MAX_LOTTI)
    for blocco in blocchi:
        try:
            risposta = await chat_json(
                credentials,
                sistema,
                blocco,
                max_tokens=4000,
                temperature=0.0,
            )
        except AiError as e:
            logger.warning("import_ai_pdf_failed", error=str(e))
            scarti.append("una parte del documento non è stata letta dall'AI")
            continue

        for voce in risposta.get("movimenti") or []:
            riga = _riga_da_json(voce)
            if riga is not None:
                righe.append(riga)

    return righe, scarti


def _spezza(testo: str, dimensione: int, massimo: int) -> List[str]:
    """Divide il testo in blocchi, senza tagliare a metà una riga."""
    blocchi: List[str] = []
    corrente: List[str] = []
    lunghezza = 0
    for riga in testo.splitlines():
        if lunghezza + len(riga) > dimensione and corrente:
            blocchi.append("\n".join(corrente))
            corrente, lunghezza = [], 0
            if len(blocchi) >= massimo:
                return blocchi
        corrente.append(riga)
        lunghezza += len(riga) + 1
    if corrente and len(blocchi) < massimo:
        blocchi.append("\n".join(corrente))
    return blocchi


def _riga_da_json(voce: Any) -> Optional[StatementRow]:
    if not isinstance(voce, dict):
        return None
    giorno = parse_date(voce.get("date"))
    importo = parse_amount(voce.get("amount"))
    esercente = pulisci(voce.get("merchant") or voce.get("description"))
    if giorno is None or importo is None or importo == 0 or not esercente:
        return None
    return StatementRow(
        date=giorno,
        amount=importo,
        merchant=esercente[:255],
        description=pulisci(voce.get("description")) or None,
    )


async def categorize_rows(
    righe: Sequence[StatementRow],
    categorie: Sequence[Any],
    *,
    rules,
    user_id: str,
    credentials: Optional[AiCredentials] = None,
) -> List[Optional[str]]:
    """
    Assegna una categoria a ogni riga, restituendo gli id nello stesso ordine.

    Tre passaggi, dal più economico al più costoso: le regole scritte
    dall'utente, le parole chiave note, e infine il modello per quello che
    resta. Senza chiave AI i primi due bastano a coprire buona parte dei
    movimenti ricorrenti.
    """
    per_id = {c.id: c for c in categorie}
    uscite = [
        {"id": c.id, "name": c.name}
        for c in categorie
        if (c.category_type or "expense") == "expense"
    ]
    entrate = [
        {"id": c.id, "name": c.name}
        for c in categorie
        if (c.category_type or "expense") == "income"
    ]

    assegnate: List[Optional[str]] = [None] * len(righe)
    da_chiedere: List[int] = []

    for i, riga in enumerate(righe):
        elenco = entrate if riga.amount > 0 else uscite
        if not elenco:
            continue

        regola = rules.find_rule(user_id, riga.merchant)
        if regola is not None and regola.category_id in per_id:
            categoria = per_id[regola.category_id]
            if (categoria.category_type or "expense") == (
                "income" if riga.amount > 0 else "expense"
            ):
                assegnate[i] = categoria.id
                continue

        per_parole = categorize_by_rules(riga.merchant, elenco)
        if per_parole and per_parole.get("category_id"):
            assegnate[i] = per_parole["category_id"]
            continue

        da_chiedere.append(i)

    if credentials is None or not da_chiedere:
        return assegnate

    esempi = [
        (esercente, per_id[categoria_id].name)
        for esercente, categoria_id in (
            rules.examples(user_id) if hasattr(rules, "examples") else []
        )
        if categoria_id in per_id
    ]
    for lotto in _lotti(da_chiedere, LOTTO)[:MAX_LOTTI]:
        await _chiedi_categorie(
            lotto, righe, assegnate, uscite, entrate, credentials, esempi
        )

    return assegnate


def _lotti(valori: List[int], dimensione: int) -> List[List[int]]:
    return [valori[i : i + dimensione] for i in range(0, len(valori), dimensione)]


async def _chiedi_categorie(
    indici: List[int],
    righe: Sequence[StatementRow],
    assegnate: List[Optional[str]],
    uscite: List[Dict[str, str]],
    entrate: List[Dict[str, str]],
    credentials: AiCredentials,
    esempi: Optional[List[tuple[str, str]]] = None,
) -> None:
    catalogo_uscite = "\n".join(f"- {c['id']} | {c['name']}" for c in uscite)
    catalogo_entrate = "\n".join(f"- {c['id']} | {c['name']}" for c in entrate)

    sistema = f"""{GUIDA_CATEGORIZZAZIONE}{blocco_esempi(esempi)}

CATEGORIE PER LE USCITE (importo negativo; id | nome)
{catalogo_uscite or "(nessuna)"}

CATEGORIE PER LE ENTRATE (importo positivo; id | nome)
{catalogo_entrate or "(nessuna)"}

Ogni movimento è su una riga: numero, nome o causale, importo, e a volte la
causale completa dopo «causale:».

Rispondi esclusivamente con un oggetto JSON:
{{"assegnazioni": [{{"i": numero della riga, "category_id": "id esatto dall'elenco"}}]}}

Usa solo gli id elencati, scegliendo fra quelli del tipo giusto. Ometti le
righe su cui non sei ragionevolmente sicuro: restano da categorizzare."""

    def riga(i: int) -> str:
        r = righe[i]
        testo = f"{i}: {r.merchant[:200]} | {r.amount:.2f} €"
        descrizione = (getattr(r, "description", None) or "").strip()
        if descrizione and descrizione.lower() != r.merchant.lower():
            testo += f" | causale: {descrizione[:200]}"
        return testo

    elenco = "\n".join(riga(i) for i in indici)

    try:
        risposta = await chat_json(
            credentials,
            sistema,
            f"Movimenti:\n{elenco}",
            max_tokens=1500,
            temperature=0.0,
        )
    except AiError as e:
        logger.warning("import_ai_categorize_failed", error=str(e))
        return

    ammessi_uscite = {c["id"] for c in uscite}
    ammessi_entrate = {c["id"] for c in entrate}

    for voce in risposta.get("assegnazioni") or []:
        if not isinstance(voce, dict):
            continue
        try:
            i = int(voce.get("i"))
        except (TypeError, ValueError):
            continue
        categoria = voce.get("category_id")
        if i not in indici or not isinstance(categoria, str):
            continue
        ammessi = ammessi_entrate if righe[i].amount > 0 else ammessi_uscite
        if categoria in ammessi:
            assegnate[i] = categoria


def dump_mapping(mapping: Optional[Mapping]) -> Optional[str]:
    """Per i log: la mappatura in una riga, senza dati dell'utente."""
    return json.dumps(mapping.as_dict()) if mapping else None
