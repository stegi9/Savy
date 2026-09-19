"""
Categorizzazione dei movimenti: parole chiave, e AI per il resto.

L'app deve restare utile anche senza intelligenza artificiale: le parole
chiave funzionano per tutti, il modello dell'utente copre quello che non
riconoscono. Il coach sta in services/coach.
"""
from typing import Any, Dict, List, Optional

import structlog

from services.ai.client import AiError, chat_json
from services.ai.credentials import AiCredentials
from services.merchant_normalization_service import MerchantNormalizationService
from utils.esercenti import contiene, normalizza

logger = structlog.get_logger()

_normalizer = MerchantNormalizationService()

# Parole chiave per la categorizzazione senza AI. Non copre tutto, ma sistema
# da sola la maggior parte delle spese ricorrenti italiane, e soprattutto
# funziona per chi non ha una chiave e a costo zero per chi ce l'ha.
KEYWORD_RULES: Dict[str, tuple[str, ...]] = {
    "spesa": (
        "esselunga", "carrefour", "conad", "lidl", "aldi", "coop", "eurospin",
        "pam", "bennet", "iper", "ipercoop", "md ", "penny", "crai", "tigros", "supermerc",
        "alimentari", "macelleria", "panificio", "fruttivendolo",
    ),
    "trasporti": (
        "trenitalia", "italo", "atm ", "atac", "gtt", "amt", "trenord",
        "uber", "taxi", "free now", "bolt", "flixbus", "autostrad", "telepass",
        "benzin", "eni ", "q8", "ip ", "tamoil", "esso", "carburant",
        "parcheggi", "aeroport", "ryanair", "easyjet", "ita airways",
    ),
    "bollette": (
        "enel", "eni gas", "a2a", "hera", "iren", "acea", "sorgenia", "illumia",
        "servizio elettrico", "acqua", "tari",
    ),
    "casa": ("affitto", "condominio", "imu"),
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


# I nomi che un utente dà alla categoria di ciascuna famiglia, dal più
# adatto al meno. Senza, chi chiama «Alimentari» la sua categoria della spesa
# (come quella creata alla registrazione) non la vedeva mai riconosciuta, e
# il supermercato finiva nella famiglia successiva.
FAMILY_NAMES: Dict[str, tuple[str, ...]] = {
    "spesa": ("spesa", "alimentar", "supermercat", "grocer"),
    "trasporti": ("trasport", "carburant", "benzina", "auto", "mobilità"),
    "bollette": ("bollett", "utenze", "utenza", "casa"),
    "casa": ("casa", "affitto", "abitazione"),
    "telefonia": ("telefon", "internet", "cellulare", "bollett", "utenze"),
    "abbonamenti": ("abbonament", "streaming"),
    "ristoranti": ("ristorant", "ristorazione", "mangiare fuori", "bar"),
    "salute": ("salute", "farmac", "medic", "sanità"),
    "shopping": ("shopping", "acquisti"),
    "svago": ("svago", "tempo libero", "intrattenimento", "divertimento"),
}


# Come si leggono i movimenti delle banche italiane. Vale per la
# categorizzazione di un movimento solo e per quella a lotti di un estratto
# conto o della banca collegata.
GUIDA_CATEGORIZZAZIONE = """Sei il categorizzatore di Savy, un'app italiana di finanza personale. \
Ricevi movimenti di conti italiani e assegni a ciascuno una delle categorie \
dell'utente.

COME LEGGERE LE CAUSALI
- «PAGAMENTO POS», «PAGAMENTO CARTA», «ACQUISTO», «CONTACTLESS», «APPLE PAY»: \
acquisto in un negozio. L'esercente è di solito dopo «PRESSO» o in fondo. \
Ignora date, orari, importi, numeri di carta e codici.
- «SDD», «ADDEBITO DIRETTO», «ADDEBITO SEPA», «RID»: domiciliazione, di \
solito utenze, telefonia, abbonamenti, rate o assicurazioni. Guarda il \
creditore.
- «BONIFICO A VOSTRO FAVORE», «ACCREDITO», «STIPENDIO», «EMOLUMENTI», \
«PENSIONE»: entrate.
- «BONIFICO» in uscita: pagamento a una persona o a un'azienda. Guarda il \
beneficiario e la causale.
- «PRELIEVO», «PRELEVAMENTO ATM», «BANCOMAT» senza esercente: contanti.
- «COMMISSIONI», «CANONE», «IMPOSTA DI BOLLO», «SPESE TENUTA CONTO»: costi \
bancari.
- «PAYPAL», «SUMUP», «SATISPAY», «NEXI», «STRIPE»: intermediari. La categoria \
dipende dall'esercente che li segue.

COME SCEGLIERE
- Classifica per cosa si è comprato, non per la parola che somiglia di più \
al nome di una categoria. Un supermercato va nella categoria della spesa \
alimentare anche se si chiama «Elite», «Il Gigante» o «Tigre».
- Supermercati, discount, alimentari, macellerie e panifici: spesa \
alimentare. Bar, ristoranti, pizzerie e consegne a domicilio: ristorazione. \
Carburante, pedaggi, treni, mezzi pubblici e parcheggi: trasporti. Luce, gas, \
acqua e rifiuti: bollette o utenze. Affitto, condominio, mutuo, arredamento \
e manutenzione: casa. Farmacie e visite: salute.
- Usa una categoria come «Casa» solo quando è davvero quella giusta, mai \
come ripiego. Assicurazioni, tasse e rate vanno in una categoria apposita se \
l'utente ce l'ha, altrimenti in «Altro» se esiste; in «Casa» o «Trasporti» \
solo se la causale dice chiaramente che riguardano la casa o l'auto.
- Se non riconosci l'esercente e la causale non dice abbastanza, non \
assegnare: un movimento da rivedere è meglio di uno sbagliato, che falsa i \
report senza che l'utente se ne accorga.
- Gli esempi dell'utente sono le sue scelte: seguili per lo stesso \
esercente e per quelli dello stesso tipo."""


def blocco_esempi(esempi: Optional[List[tuple[str, str]]]) -> str:
    """Le regole dell'utente come esempi per il modello: esercente → categoria."""
    if not esempi:
        return ""
    righe = "\n".join(f"- {esercente} → {categoria}" for esercente, categoria in esempi)
    return f"\n\nESEMPI DELL'UTENTE\n{righe}"


def _parola_trovata(haystack: str, keyword: str) -> bool:
    """
    Una parola chiave nel nome, a inizio parola.

    Le parole corte devono essere intere: «esso» dentro «presso» mandava
    ogni «PAGAMENTO POS … PRESSO …» nei trasporti, «tari» si trovava in
    «sanitari». Uno spazio finale nella parola chiave vuol dire lo stesso.
    """
    intera = keyword.endswith(" ") or len(keyword.strip()) <= 4
    return contiene(haystack, keyword.strip(), intera=intera)


def _categoria_della_famiglia(family: str, user_categories: List[Dict[str, Any]]):
    """La categoria dell'utente che somiglia di più alla famiglia, se c'è."""
    nomi = [(c, normalizza(str(c.get("name", "")))) for c in user_categories]
    for nome in FAMILY_NAMES[family]:
        for category, name in nomi:
            if name and contiene(name, nome, intera=len(nome) <= 4):
                return category
    return None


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

    haystack = normalizza(f"{merchant} {_normalizer.normalize(merchant)}")

    for family, keywords in KEYWORD_RULES.items():
        if not any(_parola_trovata(haystack, keyword) for keyword in keywords):
            continue
        # Trovata la famiglia di spesa: si cerca una categoria dell'utente che
        # le somigli, per nome. Se l'utente ha chiamato le sue categorie in
        # altro modo, non si inventa nulla.
        category = _categoria_della_famiglia(family, user_categories)
        if category is not None:
            return {
                "category_id": category["id"],
                "category_name": category["name"],
                "confidence": 0.9,
                "needs_review": False,
                "reasoning": f"Riconosciuto dal nome dell'esercente: {merchant}",
                "source": "rules",
            }
    return None


async def categorize_with_ai(
    merchant: str,
    amount: float,
    user_categories: List[Dict[str, Any]],
    description: str = "",
    date: str = "",
    credentials: Optional[AiCredentials] = None,
    esempi: Optional[List[tuple[str, str]]] = None,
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
    system_prompt = f"""{GUIDA_CATEGORIZZAZIONE}{blocco_esempi(esempi)}

CATEGORIE DISPONIBILI (id | nome)
{catalogo}

Rispondi esclusivamente con un oggetto JSON:
{{"category_id": "id esatto dall'elenco, oppure null", "confidence": 0.0-1.0, "reasoning": "una riga"}}
Con category_id null il movimento resta da rivedere."""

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
