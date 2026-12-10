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


# ---------------------------------------------------------------------------
# Regole imparate dai movimenti della banca, dove il nome è la causale intera
# ---------------------------------------------------------------------------

def _causale(giorno, importo="23,45", esercente="ELITE MARKET"):
    return (
        f"PAGAMENTO POS {importo} EUR DEL {giorno}/09/2026 CON CARTA *1234 "
        f"PRESSO {esercente}"
    )


def _categoria_di_sistema(client, headers, nome):
    categorie = client.get("/api/v1/categories", headers=headers).json()
    return next(c for c in categorie if c["name"] == nome)


def test_la_regola_imparata_vale_per_la_spesa_successiva(test_client, auth_headers):
    alimentari = _categoria_di_sistema(test_client, auth_headers, "Alimentari")
    tx = _movimento(test_client, auth_headers, _causale("01"))
    test_client.patch(
        f"/api/v1/transactions/{tx['id']}/category",
        json={"category_id": alimentari["id"]},
        headers=auth_headers,
    )

    # Si salva l'esercente, non la causale con data e importo.
    regole = test_client.get("/api/v1/rules", headers=auth_headers).json()
    assert [x["merchant_pattern"] for x in regole] == ["elite market"]

    dopo = _movimento(test_client, auth_headers, _causale("08", importo="61,20"))
    assert dopo["category_id"] == alimentari["id"]


def test_la_correzione_si_estende_ai_movimenti_simili(
    test_client, auth_headers, db_session
):
    from models.transaction import Transaction

    alimentari = _categoria_di_sistema(test_client, auth_headers, "Alimentari")
    casa = _categoria_di_sistema(test_client, auth_headers, "Casa")
    regali = _categoria(test_client, auth_headers, "Regali", "#9E0102")

    ids = [_movimento(test_client, auth_headers, _causale(g))["id"] for g in ("01", "02", "03", "04")]
    altro = _movimento(test_client, auth_headers, _causale("05", esercente="BAR CENTRALE"))["id"]
    # Come li aveva lasciati l'AI: due in Casa, uno senza categoria, e uno
    # che l'utente aveva messo apposta fra i regali.
    for id_, cat in zip(ids + [altro], [casa, casa, None, regali, casa]):
        t = db_session.get(Transaction, id_)
        t.category_id = cat["id"] if cat else None
    db_session.commit()

    r = test_client.patch(
        f"/api/v1/transactions/{ids[0]}/category",
        json={"category_id": alimentari["id"]},
        headers=auth_headers,
    )
    assert r.json()["data"]["similar_updated"] == 2

    db_session.expire_all()
    categoria = lambda i: db_session.get(Transaction, i).category_id
    assert [categoria(i) for i in ids] == [
        alimentari["id"], alimentari["id"], alimentari["id"], regali["id"]
    ]
    # Un altro esercente nella stessa categoria non si tocca.
    assert categoria(altro) == casa["id"]


def test_la_regola_non_si_applica_a_meta_parola(test_client, auth_headers):
    spesa = _categoria(test_client, auth_headers, "Spesa", "#068559")
    test_client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "esso", "category_id": spesa["id"]},
        headers=auth_headers,
    )
    tx = _movimento(test_client, auth_headers, "PAGAMENTO POS PRESSO BAR CENTRALE")
    assert tx["category_id"] != spesa["id"]


def test_due_acquisti_online_unicredit_restano_separati(
    test_client, auth_headers, db_session
):
    # UniCredit scrive l'esercente dopo l'importo. Prima Savy ricavava da
    # entrambe le causali «e-commerce del carta»: la correzione di una
    # spostava anche l'altra, e correggere l'altra rispostava la prima.
    from models.transaction import Transaction

    casa = _categoria_di_sistema(test_client, auth_headers, "Casa")
    telefono = _categoria(test_client, auth_headers, "Telefono", "#0A84FF")
    very = _movimento(
        test_client, auth_headers,
        "PAGAMENTO POS PAGAMENTO E-Commerce del 07/09/2026 CARTA 22821006 "
        "DI EUR            6,99 VERY-RICARICA AUTOMATI    MILANO",
    )["id"]
    prime = _movimento(
        test_client, auth_headers,
        "PAGAMENTO POS PAGAMENTO E-Commerce del 06/09/2026 CARTA 22821006 "
        "DI EUR            5,49 Prime Video *NV29B46D4    MILAN",
    )["id"]
    for id_ in (very, prime):
        db_session.get(Transaction, id_).category_id = casa["id"]
    db_session.commit()

    r = test_client.patch(
        f"/api/v1/transactions/{very}/category",
        json={"category_id": telefono["id"]},
        headers=auth_headers,
    )
    assert r.json()["data"]["similar_updated"] == 0

    db_session.expire_all()
    assert db_session.get(Transaction, prime).category_id == casa["id"]


def test_bonifici_con_lo_stesso_titolo_restano_separati(
    test_client, auth_headers, db_session
):
    """Molti bonifici arrivano senza beneficiario, tutti «BONIFICO DISPOSTO
    A»: categorizzarne uno spostava anche tutti gli altri."""
    from models.transaction import MerchantRule, Transaction

    casa = _categoria_di_sistema(test_client, auth_headers, "Casa")
    regali = _categoria(test_client, auth_headers, "Regali", "#9E0102")
    ids = [
        _movimento(test_client, auth_headers, "BONIFICO DISPOSTO A", importo)["id"]
        for importo in (50.0, 120.0, 30.0)
    ]
    for id_ in ids:
        db_session.get(Transaction, id_).category_id = None
    db_session.commit()

    r = test_client.patch(
        f"/api/v1/transactions/{ids[0]}/category",
        json={"category_id": regali["id"]},
        headers=auth_headers,
    )
    assert r.json()["data"]["similar_updated"] == 0

    db_session.expire_all()
    assert db_session.get(Transaction, ids[0]).category_id == regali["id"]
    assert db_session.get(Transaction, ids[1]).category_id is None
    assert db_session.get(Transaction, ids[2]).category_id is None
    # E nessuna regola che li prenderebbe tutti al prossimo arrivo.
    assert db_session.query(MerchantRule).filter(
        MerchantRule.merchant_pattern.like("%bonifico%")
    ).count() == 0

    # Lo stesso modificando il movimento intero.
    r = test_client.put(
        f"/api/v1/transactions/{ids[1]}",
        json={"category_id": casa["id"]},
        headers=auth_headers,
    )
    assert r.json()["data"]["similar_updated"] == 0
    db_session.expire_all()
    assert db_session.get(Transaction, ids[2]).category_id is None


def test_una_regola_generica_gia_salvata_non_vale_piu(
    test_client, auth_headers, db_session
):
    from models.transaction import MerchantRule

    regali = _categoria(test_client, auth_headers, "Regali", "#9E0102")
    utente_id = _movimento(test_client, auth_headers, "ESSELUNGA")["user_id"]
    db_session.add(MerchantRule(
        user_id=utente_id, merchant_pattern="bonifico disposto a",
        category_id=regali["id"],
    ))
    db_session.commit()

    tx = _movimento(test_client, auth_headers, "BONIFICO DISPOSTO A")
    assert tx["category_id"] != regali["id"]
