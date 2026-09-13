"""
Regole di categorizzazione: creazione, applicazione ai movimenti, eliminazione.
"""
from datetime import date


def _categoria(client, headers, nome, colore):
    r = client.post(
        "/api/v1/categories",
        json={"name": nome, "icon": "shopping_cart", "color": colore},
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()


def _movimento(client, headers, merchant, importo=10.0):
    r = client.post(
        "/api/v1/transactions/",
        json={"merchant": merchant, "amount": importo, "date": str(date.today())},
        headers=headers,
    )
    assert r.status_code == 200, r.text
    return r.json()["data"]


def test_crea_elenca_elimina(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")

    r = test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "  Esselunga ", "category_id": spesa["id"]},
        headers=auth_headers,
    )
    assert r.status_code == 201
    regola = r.json()
    # Normalizzata come la confronta il repository.
    assert regola["merchant_pattern"] == "esselunga"
    assert regola["category_name"] == "Spesa"
    assert regola["category_color"] == "#068559"

    r = test_client.get("/api/v1/rules", headers=auth_headers)
    assert [x["id"] for x in r.json()] == [regola["id"]]

    assert test_client.delete(f"/api/v1/rules/{regola['id']}", headers=auth_headers).status_code == 204
    assert test_client.get("/api/v1/rules", headers=auth_headers).json() == []
    assert test_client.delete(f"/api/v1/rules/{regola['id']}", headers=auth_headers).status_code == 404


def test_categoria_inesistente(test_client, auth_headers):
    r = test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "bar", "category_id": "non-esiste"},
        headers=auth_headers,
    )
    assert r.status_code == 404


def test_pattern_troppo_corto(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")
    r = test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": " a ", "category_id": spesa["id"]},
        headers=auth_headers,
    )
    assert r.status_code == 422


def test_la_regola_si_applica_per_contenimento(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")
    test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "esselunga", "category_id": spesa["id"]},
        headers=auth_headers,
    )

    tx = _movimento(test_client, auth_headers, "ESSELUNGA Via Roma 12")
    assert tx["category_id"] == spesa["id"]

    # Un esercente che non contiene il testo non viene toccato.
    altro = _movimento(test_client, auth_headers, "Bar Nazionale")
    assert altro["category_id"] != spesa["id"]


def test_vince_la_regola_piu_specifica(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")
    casa = _categoria(test_client, auth_headers, "Casa", "#9E0102")
    for pattern, cat in [("coop", spesa), ("coop casa", casa)]:
        test_client.post(
            "/api/v1/rules",
            json={"merchant_pattern": pattern, "category_id": cat["id"]},
            headers=auth_headers,
        )

    assert _movimento(test_client, auth_headers, "COOP CASA arredo")["category_id"] == casa["id"]
    assert _movimento(test_client, auth_headers, "Coop alimentari")["category_id"] == spesa["id"]


def test_la_correzione_manuale_genera_una_regola(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")
    tx = _movimento(test_client, auth_headers, "Lidl")
    r = test_client.patch(
        f"/api/v1/transactions/{tx['id']}/category",
        json={"category_id": spesa["id"]},
        headers=auth_headers,
    )
    assert r.status_code == 200

    regole = test_client.get("/api/v1/rules", headers=auth_headers).json()
    assert [(x["merchant_pattern"], x["category_id"]) for x in regole] == [("lidl", spesa["id"])]


def test_le_regole_sono_per_utente(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")
    test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "esselunga", "category_id": spesa["id"]},
        headers=auth_headers,
    )

    r = test_client.post(
        "/api/v1/auth/register",
        json={"email": "altro@example.com", "password": "TestPass123!", "full_name": "Altro"},
    )
    altri_headers = {"Authorization": f"Bearer {r.json()['access_token']}"}
    assert test_client.get("/api/v1/rules", headers=altri_headers).json() == []
