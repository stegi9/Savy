"""
Analisi di un estratto conto: CSV, Excel e PDF, senza chiave AI.

Senza AI valgono le regole: intestazioni riconoscibili per le tabelle,
righe «data … importo» per i PDF, parole chiave e regole dell'utente per
le categorie. È il percorso che devono avere tutti, chiave o no.
"""
import io
from datetime import date

import pytest
from openpyxl import Workbook

from services.statement_parser import (
    StatementError,
    parse_amount,
    parse_date,
    parse_file,
    rows_from_text,
)

CSV = (
    "Estratto conto\n"
    "IBAN IT00X\n"
    "\n"
    "Data;Descrizione;Importo\n"
    "13/09/2026;ESSELUNGA VIA ROMA;-62,40\n"
    "12/09/2026;STIPENDIO ACME;2.150,00\n"
    "11/09/2026;Trenitalia;-19,90\n"
)


def _xlsx(righe) -> bytes:
    wb = Workbook()
    foglio = wb.active
    for riga in righe:
        foglio.append(riga)
    buffer = io.BytesIO()
    wb.save(buffer)
    return buffer.getvalue()


def _pdf(testo: str) -> bytes:
    """Un PDF minimo ma valido, con il testo scritto riga per riga."""
    righe = testo.splitlines()
    comandi = ["BT", "/F1 10 Tf", "50 700 Td"]
    for i, riga in enumerate(righe):
        fuggita = riga.replace("\\", r"\\").replace("(", r"\(").replace(")", r"\)")
        if i:
            comandi.append("0 -14 Td")
        comandi.append(f"({fuggita}) Tj")
    comandi.append("ET")
    contenuto = "\n".join(comandi).encode("latin-1")

    oggetti = [
        b"<</Type/Catalog/Pages 2 0 R>>",
        b"<</Type/Pages/Kids[3 0 R]/Count 1>>",
        b"<</Type/Page/Parent 2 0 R/MediaBox[0 0 612 792]"
        b"/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>",
        b"<</Length %d>>\nstream\n" % len(contenuto) + contenuto + b"\nendstream",
        b"<</Type/Font/Subtype/Type1/BaseFont/Helvetica>>",
    ]

    pdf = bytearray(b"%PDF-1.4\n")
    offset = []
    for i, corpo in enumerate(oggetti, start=1):
        offset.append(len(pdf))
        pdf += b"%d 0 obj\n" % i + corpo + b"\nendobj\n"

    inizio_xref = len(pdf)
    pdf += b"xref\n0 %d\n" % (len(oggetti) + 1)
    pdf += b"0000000000 65535 f \n"
    for o in offset:
        pdf += b"%010d 00000 n \n" % o
    pdf += b"trailer\n<</Size %d/Root 1 0 R>>\nstartxref\n%d\n%%%%EOF\n" % (
        len(oggetti) + 1,
        inizio_xref,
    )
    return bytes(pdf)


def _analizza(client, headers, nome, contenuto, tipo="text/csv"):
    return client.post(
        "/api/v1/transactions/import/analyze",
        files={"file": (nome, contenuto, tipo)},
        headers=headers,
    )


def _categoria(client, headers, nome, colore, tipo="expense"):
    r = client.post(
        "/api/v1/categories",
        json={"name": nome, "icon": "shopping_cart", "color": colore,
              "category_type": tipo},
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()


def _conto(client, headers):
    return client.get("/api/v1/accounts", headers=headers).json()["accounts"][0]["id"]


# =============================================================================
# PARSER
# =============================================================================

@pytest.mark.parametrize(
    "testo,atteso",
    [
        ("-1.234,56", -1234.56),
        ("1,234.56", 1234.56),
        ("12,50", 12.5),
        ("€ 12,50", 12.5),
        ("(12,50)", -12.5),
        ("12,50-", -12.5),
        ("1.234", 1234.0),
        ("", None),
        ("abc", None),
    ],
)
def test_importi(testo, atteso):
    assert parse_amount(testo) == atteso


@pytest.mark.parametrize(
    "testo,atteso",
    [
        ("2026-09-13", date(2026, 9, 13)),
        ("13/09/2026", date(2026, 9, 13)),
        ("13.09.26", date(2026, 9, 13)),
        ("13 set 2026", date(2026, 9, 13)),
        ("31/02/2026", None),
        ("ieri", None),
    ],
)
def test_date(testo, atteso):
    assert parse_date(testo) == atteso


def test_file_troppo_grande():
    with pytest.raises(StatementError, match="supera"):
        parse_file("grosso.csv", b"x" * (7 * 1024 * 1024))


def test_xls_vecchio():
    with pytest.raises(StatementError, match="troppo vecchio"):
        parse_file("estratto.xls", b"qualcosa")


def test_righe_da_testo_ignorano_il_saldo():
    testo = (
        "01/09/2026 01/09/2026 PAGAMENTO POS ESSELUNGA -62,40 1.234,00\n"
        "02/09/2026 BONIFICO STIPENDIO ACME 2.150,00 3.384,00\n"
        "Saldo finale 3.384,00\n"
    )
    righe, _ = rows_from_text(testo)
    assert [(r.amount, r.merchant) for r in righe] == [
        (-62.40, "PAGAMENTO POS ESSELUNGA"),
        (2150.0, "BONIFICO STIPENDIO ACME"),
    ]


# =============================================================================
# ANALISI
# =============================================================================

def test_analisi_csv(test_client, auth_headers):
    r = _analizza(test_client, auth_headers, "estratto.csv", CSV.encode("utf-8"))
    assert r.status_code == 200, r.text
    dati = r.json()["data"]

    assert dati["kind"] == "csv"
    assert dati["method"] == "intestazioni"
    assert dati["ai_used"] is False
    assert [(x["date"], x["amount"], x["merchant"]) for x in dati["rows"]] == [
        ("2026-09-13", -62.4, "ESSELUNGA VIA ROMA"),
        ("2026-09-12", 2150.0, "STIPENDIO ACME"),
        ("2026-09-11", -19.9, "Trenitalia"),
    ]


def test_analisi_csv_dare_avere(test_client, auth_headers):
    csv = (
        "Data contabile;Causale;Dare;Avere\n"
        "01/09/2026;ESSELUNGA;62,40;\n"
        "02/09/2026;STIPENDIO;;2.150,00\n"
    )
    r = _analizza(test_client, auth_headers, "conto.csv", csv.encode("utf-8"))
    assert r.status_code == 200
    importi = [x["amount"] for x in r.json()["data"]["rows"]]
    assert importi == [-62.4, 2150.0]


def test_analisi_xlsx(test_client, auth_headers):
    contenuto = _xlsx([
        ["Movimenti del conto", None, None],
        ["Data", "Descrizione", "Importo"],
        [date(2026, 9, 13), "ESSELUNGA VIA ROMA", -62.4],
        [date(2026, 9, 12), "STIPENDIO ACME", 2150],
    ])
    r = _analizza(
        test_client, auth_headers, "estratto.xlsx", contenuto,
        "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    )
    assert r.status_code == 200, r.text
    dati = r.json()["data"]
    assert dati["kind"] == "xlsx"
    assert [(x["date"], x["amount"]) for x in dati["rows"]] == [
        ("2026-09-13", -62.4),
        ("2026-09-12", 2150.0),
    ]


def test_analisi_pdf_senza_ai(test_client, auth_headers):
    contenuto = _pdf(
        "BANCA ESEMPIO - Estratto conto\n"
        "01/09/2026 PAGAMENTO POS ESSELUNGA -62,40 1.234,00\n"
        "02/09/2026 BONIFICO STIPENDIO ACME 2.150,00 3.384,00\n"
        "03/09/2026 ADDEBITO NETFLIX -13,99 3.370,01\n"
    )
    r = _analizza(test_client, auth_headers, "estratto.pdf", contenuto,
                  "application/pdf")
    assert r.status_code == 200, r.text
    dati = r.json()["data"]
    assert dati["kind"] == "pdf"
    assert dati["ai_used"] is False
    assert [x["amount"] for x in dati["rows"]] == [-62.4, 2150.0, -13.99]


def test_pdf_illeggibile_lo_dice(test_client, auth_headers):
    contenuto = _pdf("Documento senza movimenti\nSolo testo di cortesia\n")
    r = _analizza(test_client, auth_headers, "vuoto.pdf", contenuto,
                  "application/pdf")
    assert r.status_code == 422
    assert "chiave AI" in r.json()["detail"]


def test_colonne_non_riconosciute_lo_dicono(test_client, auth_headers):
    csv = "A;B;C\n1;2;3\n4;5;6\n"
    r = _analizza(test_client, auth_headers, "strano.csv", csv.encode("utf-8"))
    assert r.status_code == 422
    assert "colonne" in r.json()["detail"]


def test_file_vuoto(test_client, auth_headers):
    r = _analizza(test_client, auth_headers, "vuoto.csv", b"")
    assert r.status_code == 400


# =============================================================================
# CATEGORIE PROPOSTE
# =============================================================================

def test_le_parole_chiave_propongono_la_categoria(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")

    csv = CSV + "10/09/2026;QZX 4417 OPERAZIONE;-31,00" + chr(10)
    r = _analizza(test_client, auth_headers, "estratto.csv", csv.encode("utf-8"))
    dati = r.json()["data"]
    righe = {x["merchant"]: x for x in dati["rows"]}

    # «esselunga» è fra le parole chiave della famiglia «spesa».
    assert righe["ESSELUNGA VIA ROMA"]["category_id"] == spesa["id"]
    assert righe["ESSELUNGA VIA ROMA"]["category_name"] == "Spesa"
    assert righe["ESSELUNGA VIA ROMA"]["category_color"] == "#068559"
    # «trenitalia» cade nella categoria «Trasporti», che ogni utente ha
    # dalla registrazione.
    assert righe["Trenitalia"]["category_name"] == "Trasporti"
    # Una descrizione che non somiglia a niente resta da categorizzare.
    assert righe["QZX 4417 OPERAZIONE"]["category_id"] is None
    assert dati["categorized"] == 2


def test_le_regole_dell_utente_hanno_la_precedenza(test_client, auth_headers):
    _categoria(test_client, auth_headers, "Spesa", "#068559")
    casa = _categoria(test_client, auth_headers, "Casa", "#9E0102")
    test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "esselunga", "category_id": casa["id"]},
        headers=auth_headers,
    )

    r = _analizza(test_client, auth_headers, "estratto.csv", CSV.encode("utf-8"))
    righe = {x["merchant"]: x for x in r.json()["data"]["rows"]}
    assert righe["ESSELUNGA VIA ROMA"]["category_id"] == casa["id"]


def test_una_categoria_di_spesa_non_va_su_un_entrata(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")
    test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "stipendio", "category_id": spesa["id"]},
        headers=auth_headers,
    )

    r = _analizza(test_client, auth_headers, "estratto.csv", CSV.encode("utf-8"))
    righe = {x["merchant"]: x for x in r.json()["data"]["rows"]}
    assert righe["STIPENDIO ACME"]["category_id"] is None


# =============================================================================
# DALL'ANALISI AL SALVATAGGIO
# =============================================================================

def test_import_usa_la_categoria_dell_anteprima(test_client, auth_headers):
    casa = _categoria(test_client, auth_headers, "Casa", "#9E0102")
    conto = _conto(test_client, auth_headers)

    analisi = _analizza(
        test_client, auth_headers, "estratto.csv", CSV.encode("utf-8")
    ).json()["data"]["rows"]
    # L'utente corregge la categoria nell'anteprima.
    analisi[0]["category_id"] = casa["id"]

    r = test_client.post(
        "/api/v1/transactions/import",
        json={"account_id": conto, "rows": analisi},
        headers=auth_headers,
    )
    assert r.status_code == 200, r.text
    assert r.json()["data"]["imported"] == 3

    movimenti = test_client.get(
        "/api/v1/transactions/", headers=auth_headers
    ).json()["data"]["transactions"]
    esselunga = next(t for t in movimenti if t["merchant"] == "ESSELUNGA VIA ROMA")
    assert esselunga["category_id"] == casa["id"]
    assert esselunga["needs_review"] is False


def test_una_categoria_di_un_altro_utente_viene_ignorata(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    r = test_client.post(
        "/api/v1/auth/register",
        json={"email": "altro@example.com", "password": "TestPass123!",
              "full_name": "Altro"},
    )
    altri = {"Authorization": f"Bearer {r.json()['access_token']}"}
    sua = _categoria(test_client, altri, "Sua", "#C719C8")

    r = test_client.post(
        "/api/v1/transactions/import",
        json={
            "account_id": conto,
            "rows": [{
                "date": "2026-09-13",
                "amount": -10.0,
                "merchant": "Qualcosa",
                "category_id": sua["id"],
            }],
        },
        headers=auth_headers,
    )
    assert r.status_code == 200
    tx = test_client.get(
        "/api/v1/transactions/", headers=auth_headers
    ).json()["data"]["transactions"][0]
    assert tx["category_id"] is None


# =============================================================================
# ANNULLARE UN IMPORT
# =============================================================================

def test_cancella_i_movimenti_importati(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    righe = _analizza(
        test_client, auth_headers, "estratto.csv", CSV.encode("utf-8")
    ).json()["data"]["rows"]
    test_client.post(
        "/api/v1/transactions/import",
        json={"account_id": conto, "rows": righe},
        headers=auth_headers,
    )
    # Un movimento scritto a mano, che non deve sparire.
    test_client.post(
        "/api/v1/transactions/",
        json={"merchant": "Scritto a mano", "amount": 5.0, "date": "2026-09-14",
              "account_id": conto, "auto_categorize": False},
        headers=auth_headers,
    )

    conteggio = test_client.get("/api/v1/transactions/imported", headers=auth_headers)
    assert conteggio.json()["data"]["count"] == 3

    r = test_client.delete("/api/v1/transactions/imported", headers=auth_headers)
    assert r.status_code == 200
    assert r.json()["data"]["deleted"] == 3

    rimasti = test_client.get(
        "/api/v1/transactions/", headers=auth_headers
    ).json()["data"]["transactions"]
    assert [t["merchant"] for t in rimasti] == ["Scritto a mano"]
    assert test_client.get(
        "/api/v1/transactions/imported", headers=auth_headers
    ).json()["data"]["count"] == 0


def test_cancella_solo_i_propri(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    righe = _analizza(
        test_client, auth_headers, "estratto.csv", CSV.encode("utf-8")
    ).json()["data"]["rows"]
    test_client.post(
        "/api/v1/transactions/import",
        json={"account_id": conto, "rows": righe},
        headers=auth_headers,
    )

    r = test_client.post(
        "/api/v1/auth/register",
        json={"email": "altro@example.com", "password": "TestPass123!",
              "full_name": "Altro"},
    )
    altri = {"Authorization": f"Bearer {r.json()['access_token']}"}
    assert test_client.delete(
        "/api/v1/transactions/imported", headers=altri
    ).json()["data"]["deleted"] == 0
    assert test_client.get(
        "/api/v1/transactions/imported", headers=auth_headers
    ).json()["data"]["count"] == 3


# =============================================================================
# FORMATO DELLE DATE E COLONNE SENZA NOMI RICONOSCIBILI
# =============================================================================

CSV_AMERICANO = (
    "Data;Operazione;Importo\n"
    "9/13/2026;Nuova Sidap;-7,19\n"
    "9/12/2026;Gelateria Della Palma;-3,80\n"
    "9/3/2026;Kafeehaus Bistrot;-1,00\n"
)

CSV_ITALIANO = (
    "Data;Operazione;Importo\n"
    "13/09/2026;Nuova Sidap;-7,19\n"
    "12/09/2026;Gelateria Della Palma;-3,80\n"
    "03/09/2026;Kafeehaus Bistrot;-1,00\n"
)


def test_date_americane_nessuna_riga_persa(test_client, auth_headers):
    """«9/13/2026» è il 13 settembre: se si legge all'italiana il mese 13
    non esiste e la riga sparisce senza dirlo."""
    dati = _analizza(
        test_client, auth_headers, "estratto.csv", CSV_AMERICANO.encode("utf-8")
    ).json()["data"]
    assert dati["skipped"] == []
    assert [r["date"] for r in dati["rows"]] == [
        "2026-09-13", "2026-09-12", "2026-09-03"
    ]


def test_date_italiane_restano_italiane(test_client, auth_headers):
    dati = _analizza(
        test_client, auth_headers, "estratto.csv", CSV_ITALIANO.encode("utf-8")
    ).json()["data"]
    assert [r["date"] for r in dati["rows"]] == [
        "2026-09-13", "2026-09-12", "2026-09-03"
    ]


def test_intestazioni_sconosciute_riconosciute_dal_contenuto(test_client, auth_headers):
    """Un file in un'altra lingua, o con un preambolo davanti, si legge
    lo stesso: una colonna di date resta una colonna di date."""
    csv = (
        "Estratto conto;;\n"
        "Intestatario: Mario Rossi;;\n"
        "Buchungstag;Verwendungszweck;Betrag\n"
        "01/09/2026;Esselunga Via Roma;-62,40\n"
        "02/09/2026;Stipendio Acme;2150,00\n"
        "03/09/2026;Trenitalia;-19,90\n"
    )
    dati = _analizza(
        test_client, auth_headers, "estratto.csv", csv.encode("utf-8")
    ).json()["data"]
    assert dati["skipped"] == []
    assert [r["merchant"] for r in dati["rows"]] == [
        "Esselunga Via Roma", "Stipendio Acme", "Trenitalia"
    ]
    assert [r["amount"] for r in dati["rows"]] == [-62.4, 2150.0, -19.9]


def test_file_senza_intestazione(test_client, auth_headers):
    csv = (
        "01/09/2026;Esselunga Via Roma;-62,40\n"
        "02/09/2026;Stipendio Acme;2150,00\n"
        "03/09/2026;Trenitalia;-19,90\n"
    )
    dati = _analizza(
        test_client, auth_headers, "estratto.csv", csv.encode("utf-8")
    ).json()["data"]
    assert len(dati["rows"]) == 3
    assert dati["rows"][0]["merchant"] == "Esselunga Via Roma"
