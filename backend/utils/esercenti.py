"""
Nomi degli esercenti così come arrivano dalle banche.

Una causale come «PAGAMENTO POS 23,45 EUR DEL 12/09/2026 CON CARTA *1234
PRESSO ELITE SUPERMERCATI» cambia a ogni spesa, mentre l'esercente resta lo
stesso. Le regole imparate dalle correzioni si salvano sull'esercente, non
sulla causale intera, altrimenti non riconoscerebbero mai la spesa dopo.
"""
import re

# Lettere accentate comprese: «caffè» è una parola sola.
_LETTERA = "a-z0-9àèéìòù"

_SPAZI = re.compile(r"\s+")

# Dopo queste parole viene il nome dell'esercente o del beneficiario. Anche
# dopo l'importo scritto «EUR 6,99», come fa UniCredit: «PAGAMENTO POS
# PAGAMENTO E-Commerce del 07/09/2026 CARTA … DI EUR 6,99 VERY-RICARICA …».
_DOPO = re.compile(
    r"\b(?:presso|c/o|a favore di|a favore|beneficiario:?|esercente:?)\s+"
    r"|\beur\s+\d{1,3}(?:\.\d{3})*,\d{2}\s+"
)

# Date, orari, importi e carte mascherate.
_RUMORE = re.compile(
    r"\b\d{1,4}[/.\-]\d{1,2}(?:[/.\-]\d{2,4})?\b"  # 12/09/2026, 12.09, 2026-09-12
    r"|\b\d{1,2}[:.]\d{2}(?::\d{2})?\b"  # 13:45, 13.45
    r"|\b\d{1,3}(?:\.\d{3})*,\d{2}\b"  # 1.234,56
    r"|[*x#]{1,}\d{3,}"  # *1234, xxxx1234
)

# Parole di servizio delle causali, tolte in testa e in coda al nome.
_SERVIZIO = {
    "pagamento", "pagam", "pag", "pos", "carta", "card", "con", "del", "dell",
    "alle", "ore", "il", "in", "data", "addebito", "add", "sdd", "sepa",
    "bonifico", "bon", "a", "di", "da", "favore", "vostro", "vs", "ns", "fav",
    "disposto", "acquisto", "acq", "operazione", "op", "eur", "euro", "n",
    "n.", "nr", "num", "visa", "mastercard", "maestro", "vpay", "v-pay",
    "debit", "debito", "credit", "credito", "bancomat", "pagobancomat",
    "contactless", "apple", "google", "pay", "rif", "cro", "trn", "presso",
    "ita", "it", "ity", "italia", "italy", "e-commerce", "ecommerce",
}

# Da qui in poi è indirizzo o forma societaria, non il nome.
_FINE_NOME = {
    "via", "viale", "v.le", "piazza", "p.za", "corso", "c.so", "largo",
    "srl", "s.r.l.", "srls", "spa", "s.p.a.", "snc", "s.n.c.", "sas", "s.a.s.",
}

# Abbastanza per distinguere «bar da gino» da «bar centrale», non tanto da
# includere la città, che per una catena cambia da un negozio all'altro.
_MAX_PAROLE = 3


def normalizza(testo: str) -> str:
    """Minuscolo e spazi singoli: la forma in cui si confrontano i nomi."""
    return _SPAZI.sub(" ", (testo or "").lower()).strip()


def chiave_esercente(testo: str) -> str:
    """
    Il nome dell'esercente dentro una causale bancaria.

    «PAGAMENTO POS DEL 12/08/2026 ESSELUNGA» → «esselunga». Un nome già
    pulito («Lidl») resta com'è. Se non resta niente di riconoscibile si
    torna al testo intero: meglio una regola troppo precisa che una che
    prende tutto.
    """
    intero = normalizza(testo)
    ultimo = None
    for m in _DOPO.finditer(intero):
        ultimo = m
    # Prima quello che segue l'ultimo «presso» o importo; se lì non resta un
    # nome («… ESSELUNGA EUR 12,34 DEL 12/09»), il nome è prima, e si
    # riprova sull'intera causale.
    for corpo in ([intero[ultimo.end():]] if ultimo else []) + [intero]:
        chiave = _nome(corpo)
        if len(chiave) >= 3:
            return chiave[:255]
    return intero[:255]


def _nome(corpo: str) -> str:
    """Le parole del nome dentro un pezzo di causale, o stringa vuota."""
    corpo = _RUMORE.sub(" ", corpo)

    parole = []
    for parola in corpo.split():
        parola = parola.strip(",;:()[]\"'-")
        if not re.search(r"[a-zàèéìòù]", parola):
            continue
        # Codici come «p0a1b2c3» o «ab123456»; «a2a» e «q8» invece restano.
        if sum(c.isdigit() for c in parola) >= 3:
            continue
        parole.append(parola)

    for i, parola in enumerate(parole):
        if i > 0 and parola in _FINE_NOME:
            parole = parole[:i]
            break
    while parole and parole[0] in _SERVIZIO:
        parole.pop(0)
    while parole and parole[-1] in _SERVIZIO | _FINE_NOME:
        parole.pop()

    return " ".join(parole[:_MAX_PAROLE])


# Parole che dicono che tipo di operazione è, non chi c'è dall'altra parte.
# Si aggiungono a quelle di servizio per capire se un nome è generico.
_GENERICHE = {
    "transaction", "transactions", "transazione", "transaktion",
    "kartentransaktion", "kartenzahlung", "payment", "transfer", "core",
    "b2b", "movimento", "bancario", "bancaria", "disposizione", "ordine",
    "ricevuto", "ricevuta", "istantaneo", "sct", "inst", "importato",
    "ordinario", "uscita", "entrata", "accredito", "fattura",
}


def generica(testo: str) -> bool:
    """
    Se un nome dice solo che tipo di operazione è, e non chi è
    l'esercente o il beneficiario.

    Molti bonifici arrivano dalla banca senza beneficiario, con la causale
    interrotta: «BONIFICO DISPOSTO A». Una regola su quel nome prenderebbe
    tutti i bonifici, e categorizzarne uno li sposterebbe tutti.
    """
    parole = [
        p.strip(",;:()[]\"'-.")
        for p in _RUMORE.sub(" ", normalizza(testo)).split()
    ]
    parole = [p for p in parole if p and re.search(r"[a-zàèéìòù]", p)]
    return all(p in _SERVIZIO or p in _GENERICHE for p in parole)


def contiene(testo: str, parola: str, intera: bool = False) -> bool:
    """
    Se `parola` compare in `testo` a inizio di parola.

    «esso» non si trova in «presso», «tari» non in «sanitari». Con `intera`
    deve anche finire lì: «iper» non trova «ipertensione».
    """
    parola = normalizza(parola)
    if not parola:
        return False
    fine = rf"(?![{_LETTERA}])" if intera else ""
    return re.search(rf"(?<![{_LETTERA}]){re.escape(parola)}{fine}", testo) is not None
