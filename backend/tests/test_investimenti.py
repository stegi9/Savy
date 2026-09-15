"""
Conti d'investimento.

Il saldo dei movimenti di un investimento dice quanto ci si è versato; il
valore lo dice il broker. Il patrimonio deve contare il secondo, e un
versamento fatto dopo aver scritto il valore deve vedersi subito.
"""
from datetime import date, timedelta

from services.keep_alive import indirizzo_da_svegliare

API = "/api/v1"


def conti(client, headers):
    r = client.get(f"{API}/accounts", headers=headers)
    assert r.status_code == 200, r.text
    return r.json()


def conto(client, headers, account_id):
    return next(c for c in conti(client, headers)["accounts"] if c["id"] == account_id)


def crea_investimento(client, headers, versato=1000.0, valore=None):
    corpo = {"name": "Broker", "account_type": "investment", "initial_balance": versato}
    if valore is not None:
        corpo["market_value"] = valore
    r = client.post(f"{API}/accounts", json=corpo, headers=headers)
    assert r.status_code == 201, r.text
    return r.json()


def trasferisci(client, headers, da, a, importo, giorno):
    r = client.post(
        f"{API}/transactions/",
        json={
            "merchant": "Versamento",
            "amount": importo,
            "transaction_type": "transfer",
            "date": str(giorno),
            "auto_categorize": False,
            "account_id": da,
            "transfer_account_id": a,
        },
        headers=headers,
    )
    assert r.status_code == 200, r.text


def test_senza_valore_vale_quanto_versato(test_client, auth_headers):
    inv = crea_investimento(test_client, auth_headers, versato=1000)

    assert inv["current_balance"] == 1000
    assert inv["book_balance"] == 1000
    assert inv["market_value"] is None
    assert inv["icon"] == "trending_up"


def test_il_valore_di_mercato_conta_nel_patrimonio(test_client, auth_headers):
    totale_prima = conti(test_client, auth_headers)["total_balance"]

    inv = crea_investimento(test_client, auth_headers, versato=1000, valore=1100)

    assert inv["current_balance"] == 1100
    assert inv["book_balance"] == 1000
    assert inv["market_value_date"] == date.today().isoformat()
    assert conti(test_client, auth_headers)["total_balance"] == totale_prima + 1100


def test_un_versamento_successivo_si_somma_al_valore(test_client, auth_headers):
    corrente = conti(test_client, auth_headers)["accounts"][0]["id"]
    inv = crea_investimento(test_client, auth_headers, versato=1000, valore=1100)
    totale_prima = conti(test_client, auth_headers)["total_balance"]

    trasferisci(
        test_client, auth_headers, corrente, inv["id"], 500, date.today() + timedelta(days=1)
    )

    dopo = conto(test_client, auth_headers, inv["id"])
    assert dopo["book_balance"] == 1500
    assert dopo["current_balance"] == 1600
    # Spostare soldi dal conto al broker non cambia il patrimonio.
    assert conti(test_client, auth_headers)["total_balance"] == totale_prima


def test_aggiornare_e_togliere_il_valore(test_client, auth_headers):
    inv = crea_investimento(test_client, auth_headers, versato=1000)

    r = test_client.put(
        f"{API}/accounts/{inv['id']}", json={"market_value": 950.5}, headers=auth_headers
    )
    assert r.json()["current_balance"] == 950.5

    r = test_client.put(
        f"{API}/accounts/{inv['id']}", json={"market_value": None}, headers=auth_headers
    )
    assert r.json()["market_value"] is None
    assert r.json()["current_balance"] == 1000


def test_un_conto_normale_ignora_il_valore_di_mercato(test_client, auth_headers):
    r = test_client.post(
        f"{API}/accounts",
        json={"name": "Corrente", "initial_balance": 10, "market_value": 99999},
        headers=auth_headers,
    )
    assert r.json()["market_value"] is None
    assert r.json()["current_balance"] == 10


def test_smettere_di_essere_investimento_toglie_il_valore(test_client, auth_headers):
    inv = crea_investimento(test_client, auth_headers, versato=1000, valore=1200)

    r = test_client.put(
        f"{API}/accounts/{inv['id']}", json={"account_type": "savings"}, headers=auth_headers
    )

    assert r.json()["market_value"] is None
    assert r.json()["current_balance"] == 1000


def test_il_risveglio_usa_l_indirizzo_di_render(monkeypatch):
    monkeypatch.setenv("RENDER_EXTERNAL_URL", "https://savy-api.onrender.com/")
    assert indirizzo_da_svegliare("") == "https://savy-api.onrender.com"
    # Quello configurato a mano ha la precedenza.
    assert indirizzo_da_svegliare("https://altro.example") == "https://altro.example"

    monkeypatch.delenv("RENDER_EXTERNAL_URL")
    assert indirizzo_da_svegliare("") is None
