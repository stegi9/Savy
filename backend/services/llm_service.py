"""
Funzioni di coaching finanziario basate su AI.

Ogni funzione riceve le credenziali dell'utente e, dove ha senso, ha un
comportamento alternativo per quando l'utente non ha configurato una chiave:
l'app deve restare utile anche senza intelligenza artificiale.
"""
from typing import Any, Dict, List, Optional

import structlog

from services.ai.client import AiError, chat_json
from services.ai.credentials import AiCredentials
from services.merchant_normalization_service import MerchantNormalizationService

logger = structlog.get_logger()

_normalizer = MerchantNormalizationService()

# Parole chiave per la categorizzazione senza AI. Non copre tutto, ma sistema
# da sola la maggior parte delle spese ricorrenti italiane, e soprattutto
# funziona per chi non ha una chiave e a costo zero per chi ce l'ha.
KEYWORD_RULES: Dict[str, tuple[str, ...]] = {
    "spesa": (
        "esselunga", "carrefour", "conad", "lidl", "aldi", "coop", "eurospin",
        "pam", "bennet", "iper", "md ", "penny", "crai", "tigros", "supermerc",
        "alimentari", "macelleria", "panificio", "fruttivendolo",
    ),
    "trasporti": (
        "trenitalia", "italo", "atm ", "atac", "gtt", "amt", "trenord",
        "uber", "taxi", "free now", "bolt", "flixbus", "autostrad", "telepass",
        "benzin", "eni ", "q8", "ip ", "tamoil", "esso", "carburant",
        "parcheggi", "aeroport", "ryanair", "easyjet", "ita airways",
    ),
    "casa": (
        "enel", "eni gas", "a2a", "hera", "iren", "acea", "sorgenia", "illumia",
        "servizio elettrico", "acqua", "affitto", "condominio", "tari", "imu",
    ),
    "telefonia": (
        "tim", "vodafone", "windtre", "iliad", "fastweb", "ho. mobile",
        "very mobile", "sky", "telecom",
    ),
    "abbonamenti": (
        "netflix", "spotify", "disney", "amazon prime", "dazn", "now tv",
        "apple.com/bill", "google storage", "youtube premium", "audible",
        "playstation", "xbox", "nintendo", "adobe", "microsoft 365", "dropbox",
        "icloud",
    ),
    "ristoranti": (
        "ristorante", "pizzeria", "trattoria", "osteria", "bar ", "caffè",
        "mcdonald", "burger king", "kfc", "just eat", "deliveroo", "glovo",
        "ubereats", "uber eats", "starbucks", "gelateria", "pasticceria",
    ),
    "salute": (
        "farmacia", "parafarmacia", "dentista", "medico", "analisi", "ottica",
        "poliambulator", "ospedale", "fisioterap",
    ),
    "shopping": (
        "amazon", "amzn", "zalando", "zara", "h&m", "decathlon", "ikea",
        "mediaworld", "unieuro", "euronics", "shein", "temu", "ebay",
        "leroy merlin", "obi ", "action",
    ),
    "svago": (
        "cinema", "teatro", "palestra", "piscina", "ticketone", "vivaticket",
        "steam", "libreria", "feltrinelli", "mondadori",
    ),
}


def categorize_by_rules(
    merchant: str, user_categories: List[Dict[str, Any]]
) -> Optional[Dict[str, Any]]:
    """
    Assegna una categoria confrontando il nome del negozio con parole chiave.

    Restituisce None se nessuna regola corrisponde o se l'utente non ha una
    categoria affine: in quel caso decide chi chiama, che può rivolgersi
    all'AI oppure lasciare la transazione da rivedere.

    Questa è la strada normale, non un ripiego: è istantanea, gratuita, non
    manda i nomi dei negozi dell'utente a un servizio esterno, e per le spese
    ricorrenti è anche più affidabile di un modello linguistico.
    """
    if not merchant or not user_categories:
        return None

    haystack = f"{merchant} {_normalizer.normalize(merchant)}".lower()

    for family, keywords in KEYWORD_RULES.items():
        if not any(keyword in haystack for keyword in keywords):
            continue
        # Trovata la famiglia di spesa: si cerca una categoria dell'utente che
        # le somigli, per nome. Se l'utente ha chiamato le sue categorie in
        # altro modo, non si inventa nulla.
        for category in user_categories:
            name = str(category.get("name", "")).lower()
            if family in name or name in family:
                return {
                    "category_id": category["id"],
                    "category_name": category["name"],
                    "confidence": 0.9,
                    "needs_review": False,
                    "reasoning": f"Riconosciuto dal nome dell'esercente: {merchant}",
                    "source": "rules",
                }
    return None


async def get_financial_advice(
    user_query: str,
    analysis_result: Dict[str, Any],
    credentials: Optional[AiCredentials] = None,
) -> Dict[str, Any]:
    """
    Risponde a una domanda sulla sostenibilità di una spesa.

    Senza credenziali restituisce comunque un verdetto, calcolato sui numeri
    invece che dedotto da un modello: meno discorsivo, ma corretto.
    """
    if credentials is None:
        return _advice_without_ai(analysis_result)

    system_prompt = """Sei Savy, un coach finanziario personale.

PERSONALITÀ
- Amichevole ma concreto, come un consulente di fiducia.
- Onesto: se una spesa non è sostenibile lo dici, ma proponi un'alternativa.

ANALISI
1. Ricava l'importo dalla domanda, anche quando è implicito (un iPhone costa
   circa 800-1200 euro).
2. Confrontalo con il saldo disponibile DOPO le bollette in arrivo.
3. Calcola quanto resterebbe dopo l'acquisto.

DECISIONE
- "affordable": resterebbero più di 500 euro.
- "caution": resterebbero fra 100 e 500 euro.
- "not_affordable": resterebbero meno di 100 euro, o si andrebbe in negativo.

STILE
- Da tre a quattro frasi, non di più.
- Mostra il calcolo chiave.
- Usa le emoji con parsimonia.

Rispondi esclusivamente con un oggetto JSON, senza testo attorno:
{"decision": "...", "reasoning": "...", "suggestion": "..."}"""

    at_risk = analysis_result.get("at_risk")
    user_prompt = f"""Domanda: "{user_query}"

Situazione finanziaria:
- Saldo attuale: €{analysis_result.get('current_balance', 0):.2f}
- Bollette in arrivo: €{analysis_result.get('total_bills', 0):.2f}
- Disponibile dopo le bollette: €{analysis_result.get('projected_balance', 0):.2f}
- Budget giornaliero: €{analysis_result.get('daily_spending_capacity', 0):.2f}
- Stato: {"fondi limitati" if at_risk else "situazione gestibile"}"""

    try:
        result = await chat_json(credentials, system_prompt, user_prompt)
    except AiError as exc:
        logger.warning("financial_advice_failed", provider=credentials.provider.id)
        # Si risponde comunque, con il calcolo: meglio un consiglio essenziale
        # che un messaggio di errore davanti a una domanda legittima.
        fallback = _advice_without_ai(analysis_result)
        fallback["reasoning"] = f"{exc.message}\n\n{fallback['reasoning']}"
        fallback["ai_error"] = exc.message
        fallback["retryable"] = exc.retryable
        return fallback

    decision = str(result.get("decision", "")).lower()
    if decision not in {"affordable", "caution", "not_affordable"}:
        # Il modello ha inventato una categoria: si ricalcola dai numeri
        # invece di riportare all'utente un verdetto non previsto.
        decision = _decide_from_numbers(analysis_result)

    return {
        "decision": decision,
        "reasoning": result.get("reasoning") or "",
        "suggestion": result.get("suggestion"),
        "source": "ai",
    }


def _decide_from_numbers(analysis_result: Dict[str, Any]) -> str:
    """Applica le stesse soglie chieste al modello, ma in modo deterministico."""
    remaining = float(analysis_result.get("projected_balance", 0) or 0)
    if remaining < 100:
        return "not_affordable"
    if remaining < 500:
        return "caution"
    return "affordable"


def _advice_without_ai(analysis_result: Dict[str, Any]) -> Dict[str, Any]:
    """Verdetto basato solo sui numeri, per chi non ha configurato l'AI."""
    decision = _decide_from_numbers(analysis_result)
    projected = float(analysis_result.get("projected_balance", 0) or 0)
    bills = float(analysis_result.get("total_bills", 0) or 0)
    daily = float(analysis_result.get("daily_spending_capacity", 0) or 0)

    messages = {
        "affordable": (
            f"Dopo le bollette in arrivo (€{bills:.2f}) ti restano €{projected:.2f}, "
            f"cioè circa €{daily:.2f} al giorno fino a fine mese. C'è margine."
        ),
        "caution": (
            f"Dopo le bollette in arrivo (€{bills:.2f}) ti restano €{projected:.2f}: "
            f"circa €{daily:.2f} al giorno. Si può fare, ma con attenzione."
        ),
        "not_affordable": (
            f"Dopo le bollette in arrivo (€{bills:.2f}) resterebbero €{projected:.2f}. "
            f"È troppo poco per affrontare imprevisti."
        ),
    }

    return {
        "decision": decision,
        "reasoning": messages[decision],
        "suggestion": (
            "Per ricevere consigli su misura, aggiungi una chiave AI in "
            "Impostazioni → Intelligenza artificiale. È gratuita con Google Gemini."
        ),
        "source": "rules",
    }


async def categorize_with_ai(
    merchant: str,
    amount: float,
    user_categories: List[Dict[str, Any]],
    description: str = "",
    date: str = "",
    credentials: Optional[AiCredentials] = None,
) -> Dict[str, Any]:
    """
    Assegna una categoria a una transazione.

    Prova prima le regole, che sono immediate e gratuite; ricorre all'AI solo
    per ciò che le regole non riconoscono. Senza categorie dell'utente non si
    decide nulla: le categorie sono sue e non vanno inventate.
    """
    if not user_categories:
        return {
            "category_id": None,
            "category_name": None,
            "confidence": 0.0,
            "needs_review": True,
            "reasoning": "Nessuna categoria configurata",
            "source": "none",
        }

    by_rules = categorize_by_rules(merchant, user_categories)
    if by_rules is not None:
        return by_rules

    if credentials is None:
        return {
            "category_id": None,
            "category_name": None,
            "confidence": 0.0,
            "needs_review": True,
            "reasoning": "Da categorizzare a mano",
            "source": "none",
        }

    catalogo = "\n".join(f"- {c['id']} | {c['name']}" for c in user_categories)
    system_prompt = f"""Assegni una categoria a una transazione bancaria.

Categorie disponibili (devi sceglierne una fra queste, nessuna esclusa e
nessuna inventata):
{catalogo}

Rispondi esclusivamente con un oggetto JSON:
{{"category_id": "id esatto dall'elenco", "confidence": 0.0-1.0, "reasoning": "una riga"}}"""

    user_prompt = f"""Esercente: {merchant}
Importo: €{amount:.2f}
Descrizione: {description or "non disponibile"}
Data: {date or "non disponibile"}"""

    try:
        result = await chat_json(
            credentials, system_prompt, user_prompt, max_tokens=256, temperature=0.0
        )
    except AiError as exc:
        logger.warning("categorization_failed", provider=credentials.provider.id)
        return {
            "category_id": None,
            "category_name": None,
            "confidence": 0.0,
            "needs_review": True,
            "reasoning": exc.message,
            "source": "none",
        }

    valid = {c["id"]: c["name"] for c in user_categories}
    category_id = result.get("category_id")
    if category_id not in valid:
        # Il modello ha restituito un identificativo che non esiste: si lascia
        # la transazione da rivedere invece di assegnarla a caso.
        logger.info("categorization_invalid_id", provider=credentials.provider.id)
        return {
            "category_id": None,
            "category_name": None,
            "confidence": 0.0,
            "needs_review": True,
            "reasoning": "Categoria non riconosciuta, da rivedere",
            "source": "none",
        }

    try:
        confidence = float(result.get("confidence", 0.8))
    except (TypeError, ValueError):
        confidence = 0.8

    return {
        "category_id": category_id,
        "category_name": valid[category_id],
        "confidence": confidence,
        "needs_review": confidence < 0.7,
        "reasoning": result.get("reasoning") or "Categorizzazione AI",
        "source": "ai",
    }
