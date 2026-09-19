"""
Il coach: un agente che risponde leggendo i dati dell'utente.

Il modello riceve il riepilogo della situazione e può chiedere il dettaglio
agli strumenti, anche più volte, prima di rispondere. Con un modello che non
supporta gli strumenti si ripiega sul solo riepilogo; senza chiave AI la
risposta è calcolata sui numeri.
"""
import json
import re
from datetime import date
from typing import Any, Dict, List, Optional

import structlog
from sqlalchemy.orm import Session

from services.ai.client import AiError, chat, chat_tools
from services.ai.credentials import AiCredentials
from services.coach.dati import DEFINIZIONI_STRUMENTI, DatiCoach, valuta
from services.coach.prompt import istruzioni

logger = structlog.get_logger()

# Chiamate al modello per una risposta. Ogni passo può usare più strumenti
# insieme; oltre questo numero il modello sta girando a vuoto.
MAX_PASSI = 6

# Quanti messaggi precedenti della conversazione si rimandano al modello.
MAX_CRONOLOGIA = 12
MAX_CARATTERI_MESSAGGIO = 2000

BASTA_RICERCHE = (
    "Hai raggiunto il numero massimo di consultazioni: rispondi ora con i dati "
    "che hai raccolto, senza chiamare altri strumenti."
)

NON_COMPLETATA = (
    "Non sono riuscito a completare l'analisi. Prova a fare una domanda più "
    "precisa, per esempio su un mese o una categoria."
)

VERDETTI = {
    "sostenibile": "affordable",
    "attenzione": "caution",
    "non sostenibile": "not_affordable",
}

_RIGA_VERDETTO = re.compile(
    r"^\W*verdetto\W*:?\W*(non sostenibile|sostenibile|attenzione)\W*\n?",
    re.IGNORECASE,
)


async def rispondi(
    db: Session,
    user_id: str,
    domanda: str,
    cronologia: Optional[List[Dict[str, str]]] = None,
    credentials: Optional[AiCredentials] = None,
    oggi: Optional[date] = None,
) -> Dict[str, Any]:
    """
    La risposta del coach a una domanda, nel contesto della conversazione.

    Restituisce {"decision", "reasoning", "suggestion", "ai_source"}:
    `decision` c'è solo quando la domanda riguarda una spesa da valutare.
    """
    dati = DatiCoach(db, user_id, oggi)
    riepilogo = dati.riepilogo()

    if credentials is None:
        return senza_ai(riepilogo, domanda)

    messaggi = _cronologia(cronologia) + [{"role": "user", "content": domanda}]
    calcolato: Optional[str] = None
    try:
        try:
            testo, calcolato = await _con_strumenti(credentials, dati, riepilogo, messaggi)
        except AiError as exc:
            # 400 e 422: il modello non accetta strumenti (capita con alcuni
            # modelli piccoli o gratuiti). Risponde lo stesso, dal riepilogo.
            if exc.status not in (400, 422):
                raise
            logger.info("coach_without_tools", provider=credentials.provider.id)
            testo = await _senza_strumenti(credentials, riepilogo, messaggi)
    except AiError as exc:
        logger.warning("coach_ai_failed", provider=credentials.provider.id)
        # Meglio un consiglio essenziale che un errore davanti a una domanda
        # legittima: si risponde con il calcolo, dicendo cosa non ha funzionato.
        risposta = senza_ai(riepilogo, domanda)
        risposta["reasoning"] = f"{exc.message}\n\n{risposta['reasoning']}"
        return risposta

    verdetto, testo = estrai_verdetto(testo)
    return {
        # Quello calcolato da valuta_spesa vale più di quello scritto dal
        # modello; senza strumenti resta solo il suo.
        "decision": calcolato or verdetto,
        "reasoning": pulisci(testo) or NON_COMPLETATA,
        "suggestion": None,
        "ai_source": "ai",
    }


async def _con_strumenti(
    credentials: AiCredentials,
    dati: DatiCoach,
    riepilogo: Dict[str, Any],
    messaggi: List[Dict[str, Any]],
) -> tuple[str, Optional[str]]:
    """Il testo della risposta, e il verdetto di valuta_spesa se è stato usato."""
    sistema = istruzioni(riepilogo, con_strumenti=True)
    strumenti = dati.strumenti()
    messaggi = list(messaggi)
    verdetto: Optional[str] = None

    for passo in range(MAX_PASSI):
        turno = await chat_tools(credentials, sistema, messaggi, DEFINIZIONI_STRUMENTI)
        if not turno.tool_calls:
            return turno.text, verdetto

        messaggi.append(
            {
                "role": "assistant",
                "content": turno.text,
                "tool_calls": turno.tool_calls,
                "raw": turno.raw,
            }
        )
        # Al penultimo passo si chiede di concludere: l'ultimo deve essere
        # una risposta, non un'altra ricerca.
        ultimo_giro = passo >= MAX_PASSI - 2
        for chiamata in turno.tool_calls:
            risultato = _esegui(strumenti, chiamata.name, chiamata.arguments)
            if chiamata.name == "valuta_spesa" and risultato.get("verdetto") in VERDETTI:
                verdetto = VERDETTI[risultato["verdetto"]]
            contenuto = json.dumps(risultato, ensure_ascii=False, default=str)
            if ultimo_giro:
                contenuto += f"\n\n{BASTA_RICERCHE}"
            messaggi.append(
                {
                    "role": "tool",
                    "tool_call_id": chiamata.id,
                    "name": chiamata.name,
                    "content": contenuto,
                }
            )
        logger.info(
            "coach_tools_used",
            step=passo,
            tools=[c.name for c in turno.tool_calls],
        )

    return turno.text or NON_COMPLETATA, verdetto


def _esegui(strumenti, nome: str, argomenti: Dict[str, Any]) -> Dict[str, Any]:
    funzione = strumenti.get(nome)
    if funzione is None:
        return {"errore": f"Lo strumento «{nome}» non esiste."}
    try:
        return funzione(**argomenti)
    except Exception as exc:  # un argomento strano non deve far cadere la risposta
        logger.warning("coach_tool_failed", tool=nome, error=type(exc).__name__)
        return {"errore": "Non sono riuscito a leggere questi dati."}


async def _senza_strumenti(
    credentials: AiCredentials,
    riepilogo: Dict[str, Any],
    messaggi: List[Dict[str, Any]],
) -> str:
    *prima, ultima = messaggi
    if prima:
        storia = "\n".join(
            f"{'Utente' if m['role'] == 'user' else 'Coach'}: {m['content']}" for m in prima
        )
        testo = f"Conversazione finora:\n{storia}\n\nNuova domanda: {ultima['content']}"
    else:
        testo = ultima["content"]
    return await chat(
        credentials,
        istruzioni(riepilogo, con_strumenti=False),
        testo,
        max_tokens=1200,
        temperature=0.3,
        json_mode=False,
    )


def _cronologia(cronologia: Optional[List[Dict[str, str]]]) -> List[Dict[str, Any]]:
    """
    I messaggi precedenti, nella forma che tutti i fornitori accettano.

    Deve cominciare dall'utente e alternare i ruoli: due messaggi consecutivi
    dello stesso ruolo si uniscono.
    """
    puliti: List[Dict[str, Any]] = []
    for m in (cronologia or [])[-MAX_CRONOLOGIA:]:
        ruolo = m.get("role")
        testo = str(m.get("content") or "").strip()[:MAX_CARATTERI_MESSAGGIO]
        if ruolo not in ("user", "assistant") or not testo:
            continue
        if not puliti and ruolo != "user":
            continue
        if puliti and puliti[-1]["role"] == ruolo:
            puliti[-1]["content"] += f"\n\n{testo}"
        else:
            puliti.append({"role": ruolo, "content": testo})
    # L'ultimo deve essere del coach: la nuova domanda segue.
    if puliti and puliti[-1]["role"] == "user":
        puliti.pop()
    return puliti


def estrai_verdetto(testo: str) -> tuple[Optional[str], str]:
    """Il verdetto sulla prima riga, se c'è, e il testo senza quella riga."""
    testo = (testo or "").strip()
    trovato = _RIGA_VERDETTO.match(testo)
    if not trovato:
        return None, testo
    return VERDETTI[trovato.group(1).lower()], testo[trovato.end():].strip()


def pulisci(testo: str) -> str:
    """Toglie il markdown che i modelli usano nonostante le istruzioni."""
    righe = []
    for riga in (testo or "").splitlines():
        riga = re.sub(r"^\s{0,3}#{1,6}\s*", "", riga)
        riga = re.sub(r"^(\s*)[-*]\s+", r"\1• ", riga)
        riga = riga.replace("**", "").replace("__", "")
        righe.append(riga.rstrip())
    return re.sub(r"\n{3,}", "\n\n", "\n".join(righe)).strip()


# ============================================================================
# SENZA AI
# ============================================================================

_IMPORTO = re.compile(
    r"(?:€\s*(\d[\d.]*(?:,\d{1,2})?))|(?:(\d[\d.]*(?:,\d{1,2})?)\s*(?:€|euro|eur\b))",
    re.IGNORECASE,
)


def _importo_nella_domanda(domanda: str) -> Optional[float]:
    trovato = _IMPORTO.search(domanda or "")
    if not trovato:
        return None
    cifra = (trovato.group(1) or trovato.group(2)).replace(".", "").replace(",", ".")
    try:
        return float(cifra)
    except ValueError:
        return None


def _euro(valore: float) -> str:
    testo = f"{valore:,.2f}".replace(",", "X").replace(".", ",").replace("X", ".")
    return f"{testo} €"


def senza_ai(riepilogo: Dict[str, Any], domanda: str) -> Dict[str, Any]:
    """
    Risposta calcolata sui numeri, per chi non ha configurato una chiave.

    Meno discorsiva di quella del modello, ma corretta: usa gli stessi saldi
    reali dei conti.
    """
    disponibile = riepilogo["disponibile_dopo_le_bollette"]
    bollette = riepilogo["bollette_ancora_da_pagare_questo_mese"]
    giorni = max(riepilogo["giorni_alla_fine_del_mese"], 1)
    importo = _importo_nella_domanda(domanda)

    base = (
        f"Hai {_euro(riepilogo['liquidita_totale'])} sui conti"
        + (f"; tolte le bollette ancora da pagare ({_euro(bollette)}) " if bollette else "; ")
        + f"restano {_euro(disponibile)}, cioè circa {_euro(disponibile / giorni)} al giorno "
        f"fino a fine mese."
    )

    decisione = None
    if importo is not None:
        # Stessa regola di valuta_spesa, che usa il coach con l'AI.
        esito = valuta(riepilogo, importo)
        decisione = VERDETTI[esito["verdetto"]]
        conclusione = {
            "affordable": "c'è margine, anche per gli imprevisti.",
            "caution": "si può fare, ma resta meno di un mese di spese normali.",
            "not_affordable": "non resterebbe abbastanza.",
        }[decisione]
        base = (
            f"{base} Tolti {_euro(importo)} e le spese normali fino a fine mese "
            f"({_euro(esito['spesa_normale_prevista_fino_a_fine_mese'])}), "
            f"resterebbero {_euro(esito['margine_dopo_la_spesa'])}: {conclusione}"
        )

    return {
        "decision": decisione,
        "reasoning": base,
        "suggestion": (
            "Per risposte su misura, come dove stai spendendo di più o come va questo mese "
            "rispetto agli altri, aggiungi una chiave AI in Impostazioni → Intelligenza "
            "artificiale. È gratuita con Google Gemini."
        ),
        "ai_source": "rules",
    }
