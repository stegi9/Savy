"""
Import da estratto conto: duplicati, regole, tipi.
"""


def _conto(client, headers):
    return client.get("/api/v1/accounts", headers=headers).json()["accounts"][0]["id"]


def _importa(client, headers, conto, righe):
    r = client.post(
        "/api/v1/transactions/import",
        json={"account_id": conto, "rows": righe},
        headers=headers,
    )
    assert r.status_code == 200, r.text
    return r.json()["data"]


def _movimenti(client, headers):
    return client.get("/api/v1/transactions/", headers=headers).json()["data"]["transactions"]


RIGHE = [
    {"date": "2026-09-01", "amount": -62.4, "merchant": "ESSELUNGA VIA ROMA"},
    {"date": "2026-09-02", "amount": 2150.0, "merchant": "STIPENDIO ACME", "description": "Settembre"},
    {"date": "2026-09-03", "amount": -19.9, "merchant": "Trenitalia"},
]


def test_importa_e_distingue_entrate_da_uscite(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    esito = _importa(test_client, auth_headers, conto, RIGHE)
    assert esito == {"imported": 3, "skipped_duplicates": 0, "needs_review": 3, "skipped_before_start": 0, "redated": 0, "matched_manual": 0}

    per_esercente = {t["merchant"]: t for t in _movimenti(test_client, auth_headers)}
    assert per_esercente["STIPENDIO ACME"]["transaction_type"] == "income"
    assert per_esercente["STIPENDIO ACME"]["amount"] == 2150.0
    assert per_esercente["ESSELUNGA VIA ROMA"]["transaction_type"] == "expense"
    assert per_esercente["ESSELUNGA VIA ROMA"]["amount"] == 62.4
    assert per_esercente["STIPENDIO ACME"]["description"] == "Settembre"


def test_reimportare_lo_stesso_file_non_raddoppia(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    _importa(test_client, auth_headers, conto, RIGHE)
    esito = _importa(test_client, auth_headers, conto, RIGHE)
    assert esito["imported"] == 0
    assert esito["skipped_duplicates"] == 3
    assert len(_movimenti(test_client, auth_headers)) == 3


def test_due_righe_identiche_nel_file_sono_due_movimenti(test_client, auth_headers):
    """Due caffè da un euro lo stesso giorno nello stesso bar sono due
    spese vere: l'estratto conto le elenca entrambe e vanno importate
    entrambe."""
    conto = _conto(test_client, auth_headers)
    esito = _importa(test_client, auth_headers, conto, [RIGHE[0], RIGHE[0]])
    assert esito["imported"] == 2
    assert esito["skipped_duplicates"] == 0
    assert len(_movimenti(test_client, auth_headers)) == 2


def test_reimportare_un_file_con_righe_ripetute_non_raddoppia(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    doppie = [RIGHE[0], RIGHE[0], RIGHE[1]]
    _importa(test_client, auth_headers, conto, doppie)
    esito = _importa(test_client, auth_headers, conto, doppie)
    assert esito["imported"] == 0
    assert esito["skipped_duplicates"] == 3
    assert len(_movimenti(test_client, auth_headers)) == 3


def test_riconosce_un_movimento_inserito_a_mano(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    r = test_client.post(
        "/api/v1/transactions/",
        json={"merchant": "Esselunga Via Roma", "amount": 62.4, "date": "2026-09-01",
              "account_id": conto, "auto_categorize": False},
        headers=auth_headers,
    )
    assert r.status_code == 200
    esito = _importa(test_client, auth_headers, conto, [RIGHE[0]])
    assert esito == {"imported": 0, "skipped_duplicates": 1, "needs_review": 0, "skipped_before_start": 0, "redated": 0, "matched_manual": 0}


def test_applica_le_regole(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    spesa = test_client.post(
        "/api/v1/categories",
        json={"name": "Spesa", "icon": "shopping_cart", "color": "#068559"},
        headers=auth_headers,
    ).json()
    test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "esselunga", "category_id": spesa["id"]},
        headers=auth_headers,
    )

    esito = _importa(test_client, auth_headers, conto, RIGHE)
    assert esito["imported"] == 3
    assert esito["needs_review"] == 2

    per_esercente = {t["merchant"]: t for t in _movimenti(test_client, auth_headers)}
    assert per_esercente["ESSELUNGA VIA ROMA"]["category_id"] == spesa["id"]
    assert per_esercente["ESSELUNGA VIA ROMA"]["needs_review"] is False
    assert per_esercente["Trenitalia"]["needs_review"] is True


def test_una_regola_di_spesa_non_si_applica_a_un_entrata(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    spesa = test_client.post(
        "/api/v1/categories",
        json={"name": "Spesa", "icon": "shopping_cart", "color": "#068559"},
        headers=auth_headers,
    ).json()
    test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "acme", "category_id": spesa["id"]},
        headers=auth_headers,
    )
    _importa(test_client, auth_headers, conto, [RIGHE[1]])
    tx = _movimenti(test_client, auth_headers)[0]
    assert tx["transaction_type"] == "income"
    assert tx["category_id"] is None


def test_le_righe_a_zero_vengono_ignorate(test_client, auth_headers):
    conto = _conto(test_client, auth_headers)
    esito = _importa(test_client, auth_headers, conto,
                     [{"date": "2026-09-01", "amount": 0, "merchant": "Nulla"}])
    assert esito["imported"] == 0
    assert _movimenti(test_client, auth_headers) == []


def test_conto_di_un_altro_utente(test_client, auth_headers):
    r = test_client.post(
        "/api/v1/auth/register",
        json={"email": "altro@example.com", "password": "TestPass123!", "full_name": "Altro"},
    )
    altri = {"Authorization": f"Bearer {r.json()['access_token']}"}
    conto_altrui = _conto(test_client, altri)
    r = test_client.post(
        "/api/v1/transactions/import",
        json={"account_id": conto_altrui, "rows": RIGHE},
        headers=auth_headers,
    )
    assert r.status_code == 404
