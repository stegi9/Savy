"""Il nome dell'esercente ricavato dalle causali bancarie."""
import pytest

from utils.esercenti import chiave_esercente, contiene, generica


@pytest.mark.parametrize(
    "causale,chiave",
    [
        ("PAGAMENTO POS 23,45 EUR DEL 12/09/2026 CON CARTA *1234 PRESSO ELITE SUPERMERCATI",
         "elite supermercati"),
        ("Pagamento Visa Debit ELITE SUPERMERCATI SRL VIA APPIA 12 ROMA ITA 12/09",
         "elite supermercati"),
        ("CARTA 12/08 ORE 13.45 BAR CENTRALE", "bar centrale"),
        ("PAGAMENTO POS DEL 12/08/2026 ESSELUNGA", "esselunga"),
        ("PAGAMENTO POS 1234 ESSELUNGA", "esselunga"),
        ("ADDEBITO NETFLIX", "netflix"),
        ("BONIFICO A FAVORE DI MARIO ROSSI RIF 123456", "mario rossi"),
        ("SPOTIFY P0A1B2C3", "spotify"),
        ("A2A ENERGIA SPA", "a2a energia"),
        ("Lidl", "lidl"),
        # UniCredit: il nome viene dopo l'importo. Prima entrambi davano
        # «e-commerce del carta», e correggere uno spostava anche l'altro.
        ("PAGAMENTO POS PAGAMENTO E-Commerce del 07/09/2026 CARTA 22821006 "
         "DI EUR            6,99 VERY-RICARICA AUTOMATI    MILANO",
         "very-ricarica automati milano"),
        ("PAGAMENTO POS PAGAMENTO E-Commerce del 06/09/2026 CARTA 22821006 "
         "DI EUR            5,49 Prime Video *NV29B46D4    MILAN",
         "prime video milan"),
        # L'importo in mezzo senza niente dopo: il nome è prima.
        ("PAGAMENTO POS ESSELUNGA EUR 12,34 DEL 12/09/2026", "esselunga"),
        # Se non resta un nome, meglio il testo intero che una regola vuota.
        ("PAGAMENTO POS 12,00", "pagamento pos 12,00"),
    ],
)
def test_chiave_esercente(causale, chiave):
    assert chiave_esercente(causale) == chiave


def test_contiene_a_inizio_parola():
    assert contiene("pagamento pos esselunga", "esselunga")
    assert contiene("supermercati elite", "supermerc")
    assert not contiene("pagamento presso bar", "esso")
    assert not contiene("iperbole", "iper", intera=True)
    assert contiene("iper la grande i", "iper", intera=True)


@pytest.mark.parametrize("nome", [
    "BONIFICO DISPOSTO A",
    "Bonifico disposto a favore di",
    "Card Transaction",
    "ADDEBITO SDD CORE",
    "PAGAMENTO POS DEL 12/08/2026 CARTA *1234",
    "Movimento bancario",
    "",
])
def test_nomi_generici(nome):
    assert generica(nome)


@pytest.mark.parametrize("nome", [
    "ESSELUNGA", "BONIFICO A MARIO ROSSI", "PRELIEVO BANCOMAT", "Trade Republic",
])
def test_nomi_non_generici(nome):
    assert not generica(nome)
