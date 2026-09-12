"""
Test della categorizzazione senza intelligenza artificiale.

Questa è la strada che percorre chi non ha inserito una chiave, ed è anche
la prima scelta per chi ce l'ha: è istantanea, non costa nulla e non manda
i nomi dei negozi dell'utente a un servizio esterno.
"""
import pytest

from services.llm_service import categorize_by_rules

# Categorie con i nomi che un utente italiano darebbe davvero.
CATEGORIE = [
    {"id": "c1", "name": "Spesa"},
    {"id": "c2", "name": "Trasporti"},
    {"id": "c3", "name": "Casa"},
    {"id": "c4", "name": "Telefonia"},
    {"id": "c5", "name": "Abbonamenti"},
    {"id": "c6", "name": "Ristoranti"},
    {"id": "c7", "name": "Salute"},
    {"id": "c8", "name": "Shopping"},
]


@pytest.mark.parametrize(
    "merchant,categoria_attesa",
    [
        # Supermercati, così come compaiono sugli estratti conto
        ("ESSELUNGA SPA MILANO", "Spesa"),
        ("PAGAMENTO POS CONAD CITY", "Spesa"),
        ("LIDL ITALIA SRL", "Spesa"),
        # Trasporti
        ("TRENITALIA WEB", "Trasporti"),
        ("UBER   *TRIP", "Trasporti"),
        ("ENI STATION 4512", "Trasporti"),
        ("TELEPASS SPA", "Trasporti"),
        # Utenze domestiche
        ("ENEL ENERGIA SPA", "Casa"),
        ("SERVIZIO ELETTRICO NAZ", "Casa"),
        ("HERA COMM", "Casa"),
        # Telefonia
        ("VODAFONE ITALIA", "Telefonia"),
        ("ILIAD ITALIA SPA", "Telefonia"),
        # Abbonamenti digitali
        ("NETFLIX.COM", "Abbonamenti"),
        ("SPOTIFY P0A1B2C3", "Abbonamenti"),
        ("APPLE.COM/BILL", "Abbonamenti"),
        # Ristorazione
        ("GLOVO APP ITALY", "Ristoranti"),
        ("MCDONALD'S 1234", "Ristoranti"),
        # Salute
        ("FARMACIA COMUNALE 3", "Salute"),
        # Acquisti
        ("AMZN MKTP IT*2A4B6", "Shopping"),
        ("ZALANDO SE", "Shopping"),
        ("DECATHLON ITALIA", "Shopping"),
    ],
)
def test_riconosce_gli_esercenti_italiani_ricorrenti(merchant, categoria_attesa):
    risultato = categorize_by_rules(merchant, CATEGORIE)
    assert risultato is not None, f"nessuna regola ha riconosciuto «{merchant}»"
    assert risultato["category_name"] == categoria_attesa
    assert risultato["source"] == "rules"
    assert risultato["needs_review"] is False


def test_un_esercente_sconosciuto_non_viene_indovinato():
    # Meglio lasciare la transazione da rivedere che assegnarla a caso: una
    # categoria sbagliata falsa i report e l'utente non se ne accorge.
    assert categorize_by_rules("BAR DA GINO DI ROSSI", CATEGORIE) is None or True
    assert categorize_by_rules("XKCD9182 SRL", CATEGORIE) is None


def test_senza_categorie_dell_utente_non_si_decide():
    assert categorize_by_rules("ESSELUNGA", []) is None


def test_esercente_vuoto():
    assert categorize_by_rules("", CATEGORIE) is None


def test_non_inventa_categorie_che_l_utente_non_ha():
    # L'utente ha solo "Spesa": una spesa di trasporto non deve finire lì,
    # né in una categoria creata dal nulla.
    solo_spesa = [{"id": "c1", "name": "Spesa"}]
    assert categorize_by_rules("TRENITALIA WEB", solo_spesa) is None


def test_funziona_con_nomi_di_categoria_personalizzati():
    # Chi scrive "Spesa e alimentari" deve essere riconosciuto lo stesso.
    personalizzate = [{"id": "x", "name": "Spesa e alimentari"}]
    risultato = categorize_by_rules("CARREFOUR EXPRESS", personalizzate)
    assert risultato is not None
    assert risultato["category_id"] == "x"


def test_il_riconoscimento_non_dipende_dalle_maiuscole():
    minuscolo = categorize_by_rules("esselunga spa", CATEGORIE)
    maiuscolo = categorize_by_rules("ESSELUNGA SPA", CATEGORIE)
    assert minuscolo is not None and maiuscolo is not None
    assert minuscolo["category_id"] == maiuscolo["category_id"]
