"""
Test suite for report and analytics endpoints.
"""
from datetime import date, timedelta

def test_spending_report_empty(test_client, auth_headers):
    """Test spending report with no data."""
    response = test_client.post(
        "/api/v1/reports/spending",
        json={
            "period": "custom",
            "start_date": str(date.today()),
            "end_date": str(date.today())
        },
        headers=auth_headers
    )
    assert response.status_code == 200
    data = response.json()["data"]
    assert data["total_spent"] == 0.0
    assert len(data["categories"]) == 0

def test_spending_report_with_data(test_client, auth_headers):
    """Test spending report with transactions."""
    # Due spese in due categorie diverse. La creazione non accetta una
    # categoria (senza AI finirebbero entrambe fra le "non categorizzate"):
    # si crea la categoria e poi la si assegna, come fa l'app.
    def spesa(merchant, amount, category_name, color):
        categoria = test_client.post(
            "/api/v1/categories",
            json={"name": category_name, "icon": "shopping_cart", "color": color},
            headers=auth_headers,
        ).json()
        tx = test_client.post(
            "/api/v1/transactions/",
            json={
                "merchant": merchant,
                "amount": amount,
                "date": str(date.today()),
                "auto_categorize": False,
            },
            headers=auth_headers,
        ).json()["data"]
        risposta = test_client.patch(
            f"/api/v1/transactions/{tx['id']}/category",
            json={"category_id": categoria["id"]},
            headers=auth_headers,
        )
        assert risposta.status_code == 200

    spesa("Shop A", 50.0, "Shopping", "#C719C8")
    spesa("Food B", 30.0, "Food", "#068559")
    
    response = test_client.post(
        "/api/v1/reports/spending",
        json={
            "period": "custom",
            "start_date": str(date.today()),
            "end_date": str(date.today())
        },
        headers=auth_headers
    )
    
    data = response.json()["data"]
    assert data["total_spent"] == 80.0
    assert len(data["categories"]) >= 2

def test_deep_dive_monthly(test_client, auth_headers):
    """Test deep dive analytics for monthly period."""
    response = test_client.post(
        "/api/v1/analytics/deep-dive",
        json={"period": "monthly"},
        headers=auth_headers
    )
    assert response.status_code == 200
    data = response.json()["data"]
    assert "total_spent" in data
    assert "spending_velocity" in data
    assert "ai_insights" in data

def test_deep_dive_uncategorized_handling(test_client, auth_headers):
    """
    Test deep dive with uncategorized transactions (null category_id).
    This validates the recent regression fix.
    """
    # Create transaction without explicit category (simulating Salt Edge sync)
    test_client.post(
        "/api/v1/transactions/",
        json={
            "merchant": "Mystery Charge",
            "amount": 100.0,
            "date": str(date.today())
        },
        headers=auth_headers
    )
    
    response = test_client.post(
        "/api/v1/analytics/deep-dive",
        json={"period": "monthly"},
        headers=auth_headers
    )
    
    assert response.status_code == 200
    data = response.json()["data"]
    # Should not be empty
    assert data["total_spent"] >= 100.0
    # Comparison shouldn't crash
    assert isinstance(data["categories_comparison"], list)

def test_deep_dive_invalid_period(test_client, auth_headers):
    """Test deep dive with invalid period."""
    # Using 'monthly' because validation is weak or defaults? 
    # Actually schema might enforce it. Let's try "century"
    # If using Pydantic Enum it fails 422, if string it might 200 but default.
    # Let's check status.
    response = test_client.post(
        "/api/v1/analytics/deep-dive",
        json={"period": "century"},
        headers=auth_headers
    )
    # Depending on implementation, might default to monthly or error.
    # Assuming standard behavior, if not validated it returns 200.
    # But if strict, 422.
    # Let's verify it doesn't crash 500.
    assert response.status_code != 500

def test_report_calculations(test_client, auth_headers):
    """Verify sum of categories equals total spent."""
    # Add expenses
    test_client.post("/api/v1/transactions/", json={"merchant":"A","amount":10,"date":str(date.today())}, headers=auth_headers)
    test_client.post("/api/v1/transactions/", json={"merchant":"B","amount":20,"date":str(date.today())}, headers=auth_headers)
    
    response = test_client.post(
        "/api/v1/reports/spending",
        json={"period": "monthly"},
        headers=auth_headers
    )
    data = response.json()["data"]
    
    cat_sum = sum(c["total_spent"] for c in data["categories"])
    # Floating point issues might occur, use close check
    assert abs(cat_sum - data["total_spent"]) < 0.01


# ---------------------------------------------------------------------------
# Filtri: periodo scelto a mano e categorie
# ---------------------------------------------------------------------------


def _categoria(test_client, auth_headers, nome, colore="#068559"):
    return test_client.post(
        "/api/v1/categories",
        json={"name": nome, "icon": "shopping_cart", "color": colore},
        headers=auth_headers,
    ).json()["id"]


def _spesa(test_client, auth_headers, merchant, importo, categoria=None, giorno=None):
    tx = test_client.post(
        "/api/v1/transactions/",
        json={
            "merchant": merchant,
            "amount": importo,
            "date": str(giorno or date.today()),
            "auto_categorize": False,
        },
        headers=auth_headers,
    ).json()["data"]
    if categoria:
        test_client.patch(
            f"/api/v1/transactions/{tx['id']}/category",
            json={"category_id": categoria},
            headers=auth_headers,
        )
    return tx


def _report(test_client, auth_headers, **corpo):
    risposta = test_client.post(
        "/api/v1/reports/spending", json=corpo, headers=auth_headers
    )
    assert risposta.status_code == 200, risposta.text
    return risposta.json()["data"]


def test_il_filtro_per_categoria_restringe_il_totale(test_client, auth_headers):
    spesa_id = _categoria(test_client, auth_headers, "Spesa")
    casa_id = _categoria(test_client, auth_headers, "Casa", "#C719C8")
    _spesa(test_client, auth_headers, "Esselunga", 40.0, spesa_id)
    _spesa(test_client, auth_headers, "Affitto", 600.0, casa_id)

    intero = _report(test_client, auth_headers, period="monthly")
    assert intero["total_spent"] == 640.0

    solo_spesa = _report(
        test_client, auth_headers, period="monthly", category_ids=[spesa_id]
    )
    assert solo_spesa["total_spent"] == 40.0
    assert [c["category_name"] for c in solo_spesa["categories"]] == ["Spesa"]
    assert solo_spesa["category_ids"] == [spesa_id]


def test_il_filtro_vuoto_non_filtra_niente(test_client, auth_headers):
    """Nessuna categoria scelta vuol dire «tutte», non «nessuna»."""
    spesa_id = _categoria(test_client, auth_headers, "Spesa")
    _spesa(test_client, auth_headers, "Esselunga", 40.0, spesa_id)

    assert (
        _report(test_client, auth_headers, period="monthly", category_ids=[])[
            "total_spent"
        ]
        == 40.0
    )


def test_si_possono_isolare_i_movimenti_senza_categoria(test_client, auth_headers):
    spesa_id = _categoria(test_client, auth_headers, "Spesa")
    _spesa(test_client, auth_headers, "Esselunga", 40.0, spesa_id)
    _spesa(test_client, auth_headers, "Addebito misterioso", 15.0)

    senza = _report(
        test_client, auth_headers, period="monthly", category_ids=["none"]
    )
    assert senza["total_spent"] == 15.0
    assert [c["category_name"] for c in senza["categories"]] == ["Non categorizzate"]


def test_il_filtro_per_categoria_non_tocca_le_entrate(test_client, auth_headers):
    """
    Le categorie di entrata sono altre: filtrando due categorie di spesa,
    lo stipendio non deve sparire dal report.
    """
    spesa_id = _categoria(test_client, auth_headers, "Spesa")
    _spesa(test_client, auth_headers, "Esselunga", 40.0, spesa_id)
    test_client.post(
        "/api/v1/transactions/",
        json={
            "merchant": "Stipendio",
            "amount": 2000.0,
            "date": str(date.today()),
            "transaction_type": "income",
            "auto_categorize": False,
        },
        headers=auth_headers,
    )

    filtrato = _report(
        test_client, auth_headers, period="monthly", category_ids=[spesa_id]
    )
    assert filtrato["total_income"] == 2000.0
    assert filtrato["total_spent"] == 40.0


def test_un_anno_intero_si_chiede_con_le_date(test_client, auth_headers):
    oggi = date.today()
    _spesa(test_client, auth_headers, "Di oggi", 30.0)

    anno = _report(
        test_client,
        auth_headers,
        period="custom",
        start_date=str(date(oggi.year, 1, 1)),
        end_date=str(date(oggi.year, 12, 31)),
    )
    assert anno["total_spent"] == 30.0

    # L'anno scorso non contiene niente: la spesa è di oggi.
    precedente = _report(
        test_client,
        auth_headers,
        period="custom",
        start_date=str(date(oggi.year - 1, 1, 1)),
        end_date=str(date(oggi.year - 1, 12, 31)),
    )
    assert precedente["total_spent"] == 0.0


def test_deep_dive_su_un_periodo_scelto_a_mano(test_client, auth_headers):
    oggi = date.today()
    _spesa(test_client, auth_headers, "Di oggi", 100.0)

    risposta = test_client.post(
        "/api/v1/analytics/deep-dive",
        json={
            "period": "custom",
            "start_date": str(oggi - timedelta(days=6)),
            "end_date": str(oggi),
        },
        headers=auth_headers,
    )
    assert risposta.status_code == 200, risposta.text
    dati = risposta.json()["data"]
    assert dati["total_spent"] == 100.0
    # Il confronto è con la settimana prima, non con «il mese scorso».
    assert dati["previous_end_date"].startswith(str(oggi - timedelta(days=7)))
    assert dati["previous_start_date"].startswith(str(oggi - timedelta(days=13)))


def test_la_proiezione_di_un_periodo_finito_e_il_totale(test_client, auth_headers):
    """
    Su un periodo già chiuso non c'è niente da proiettare: moltiplicare
    per i giorni passati da allora darebbe una cifra senza senso.
    """
    oggi = date.today()
    inizio = oggi - timedelta(days=40)
    _spesa(test_client, auth_headers, "Vecchia", 50.0, giorno=inizio + timedelta(days=1))

    dati = test_client.post(
        "/api/v1/analytics/deep-dive",
        json={
            "period": "custom",
            "start_date": str(inizio),
            "end_date": str(inizio + timedelta(days=9)),
        },
        headers=auth_headers,
    ).json()["data"]

    assert dati["total_spent"] == 50.0
    assert abs(dati["projected_end_of_month"] - 50.0) < 0.01
