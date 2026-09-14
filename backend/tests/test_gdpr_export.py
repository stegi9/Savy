"""
Esportazione dei dati: deve funzionare, e dire da dove arriva ogni movimento.
"""


def test_esporta_i_dati_con_l_origine_dei_movimenti(test_client, auth_headers):
    conto = test_client.get("/api/v1/accounts", headers=auth_headers).json()["accounts"][0]["id"]
    r = test_client.post(
        "/api/v1/transactions/import",
        json={
            "account_id": conto,
            "rows": [{"date": "2026-09-01", "amount": -10, "merchant": "BAR"}],
        },
        headers=auth_headers,
    )
    assert r.status_code == 200, r.text

    esportazione = test_client.get("/api/v1/gdpr/export-data", headers=auth_headers)
    assert esportazione.status_code == 200, esportazione.text
    dati = esportazione.json()

    [movimento] = dati["transactions"]
    assert movimento["source"] == "file"
    assert movimento["type"] == "expense"
    assert movimento["account_id"] == conto
    assert dati["categories"], "le categorie predefinite mancano dall'esportazione"
