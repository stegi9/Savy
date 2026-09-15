"""
Modifica dei movimenti, filtro per categoria e giorno da cui Savy li tiene.

La modifica tocca i punti delicati di tutto il resto: il saldo, che si
ricava dai movimenti; la categoria, che deve restare del tipo giusto; e i
doppioni, perché un movimento della banca modificato non deve tornare alla
sincronizzazione successiva.
"""
from datetime import date, timedelta

from config import settings

API = "/api/v1"


def conti(client, headers):
    r = client.get(f"{API}/accounts", headers=headers)
    assert r.status_code == 200, r.text
    return r.json()


def saldo(client, headers, account_id):
    return next(c for c in conti(client, headers)["accounts"] if c["id"] == account_id)[
        "current_balance"
    ]


def crea_conto(client, headers, nome, saldo_iniziale=0.0):
    r = client.post(
        f"{API}/accounts",
        json={"name": nome, "initial_balance": saldo_iniziale},
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()["id"]


def crea(client, headers, importo=50.0, tipo="expense", nome="Supermercato", **extra):
    r = client.post(
        f"{API}/transactions/",
        json={
            "merchant": nome,
            "amount": importo,
            "transaction_type": tipo,
            "date": str(date.today()),
            "auto_categorize": False,
            **extra,
        },
        headers=headers,
    )
    assert r.status_code == 200, r.text
    return r.json()["data"]


def modifica(client, headers, movimento_id, **campi):
    return client.put(f"{API}/transactions/{movimento_id}", json=campi, headers=headers)


def categoria(client, headers, tipo):
    r = client.get(f"{API}/categories", headers=headers)
    assert r.status_code == 200, r.text
    for c in r.json():
        if c["category_type"] == tipo:
            return c
    # Le categorie iniziali non coprono ogni tipo: quella che manca si crea.
    r = client.post(
        f"{API}/categories",
        json={"name": f"Prova {tipo}", "category_type": tipo},
        headers=headers,
    )
    assert r.status_code in (200, 201), r.text
    dati = r.json()
    return dati.get("data", dati)


class TestModifica:
    def test_una_spesa_diventa_entrata(self, test_client, auth_headers):
        m = crea(test_client, auth_headers, importo=50)
        conto = conti(test_client, auth_headers)["accounts"][0]["id"]
        prima = saldo(test_client, auth_headers, conto)

        r = modifica(test_client, auth_headers, m["id"], transaction_type="income")

        assert r.status_code == 200, r.text
        assert r.json()["data"]["transaction_type"] == "income"
        # Da −50 a +50: il saldo sale del doppio.
        assert saldo(test_client, auth_headers, conto) == prima + 100

    def test_cambia_importo_descrizione_e_data(self, test_client, auth_headers):
        m = crea(test_client, auth_headers)
        ieri = date.today() - timedelta(days=1)

        r = modifica(
            test_client,
            auth_headers,
            m["id"],
            merchant="  Esselunga  ",
            amount=12.5,
            date=str(ieri),
            description="Spesa del weekend",
        )

        dati = r.json()["data"]
        assert dati["merchant"] == "Esselunga"
        assert dati["amount"] == 12.5
        assert dati["date"] == ieri.isoformat()
        assert dati["description"] == "Spesa del weekend"

    def test_la_categoria_scelta_diventa_una_regola(self, test_client, auth_headers):
        spesa = categoria(test_client, auth_headers, "expense")
        m = crea(test_client, auth_headers, nome="Bar Centrale")

        r = modifica(test_client, auth_headers, m["id"], category_id=spesa["id"])

        assert r.json()["data"]["category_id"] == spesa["id"]
        assert r.json()["data"]["needs_review"] is False
        # Il prossimo movimento dello stesso esercente la riceve da solo.
        nuovo = crea(test_client, auth_headers, nome="Bar Centrale")
        assert nuovo["category_id"] == spesa["id"]

    def test_cambiando_tipo_la_categoria_non_adatta_si_toglie(self, test_client, auth_headers):
        spesa = categoria(test_client, auth_headers, "expense")
        m = crea(test_client, auth_headers, nome="Rimborso")
        modifica(test_client, auth_headers, m["id"], category_id=spesa["id"])

        r = modifica(test_client, auth_headers, m["id"], transaction_type="income")

        dati = r.json()["data"]
        assert dati["category_id"] is None
        assert dati["needs_review"] is True

    def test_una_categoria_del_tipo_sbagliato_si_rifiuta(self, test_client, auth_headers):
        entrata = categoria(test_client, auth_headers, "income")
        m = crea(test_client, auth_headers)

        r = modifica(test_client, auth_headers, m["id"], category_id=entrata["id"])

        assert r.status_code == 400

    def test_un_entrata_diventa_trasferimento_in_arrivo(self, test_client, auth_headers):
        corrente = conti(test_client, auth_headers)["accounts"][0]["id"]
        risparmio = crea_conto(test_client, auth_headers, "Risparmio", 1000)
        m = crea(test_client, auth_headers, importo=200, tipo="income", account_id=corrente)
        totale_prima = conti(test_client, auth_headers)["total_balance"]

        r = modifica(
            test_client,
            auth_headers,
            m["id"],
            transaction_type="transfer",
            account_id=risparmio,
            transfer_account_id=corrente,
        )

        assert r.status_code == 200, r.text
        # I 200 € non arrivano più da fuori: escono dal risparmio. Il conto
        # corrente resta dov'era, il patrimonio perde l'entrata inventata.
        assert saldo(test_client, auth_headers, risparmio) == 800
        assert conti(test_client, auth_headers)["total_balance"] == totale_prima - 200
        assert r.json()["data"]["category_id"] is None

    def test_un_trasferimento_senza_destinazione_si_rifiuta(self, test_client, auth_headers):
        m = crea(test_client, auth_headers)
        r = modifica(test_client, auth_headers, m["id"], transaction_type="transfer")
        assert r.status_code == 400

    def test_un_trasferimento_torna_spesa(self, test_client, auth_headers):
        corrente = conti(test_client, auth_headers)["accounts"][0]["id"]
        risparmio = crea_conto(test_client, auth_headers, "Risparmio")
        m = crea(
            test_client, auth_headers, importo=30, tipo="transfer",
            account_id=corrente, transfer_account_id=risparmio,
        )

        r = modifica(test_client, auth_headers, m["id"], transaction_type="expense")

        assert r.json()["data"]["transfer_account_id"] is None
        assert saldo(test_client, auth_headers, risparmio) == 0

    def test_il_movimento_di_un_altro_non_si_tocca(self, test_client, auth_headers):
        m = crea(test_client, auth_headers)
        altro = test_client.post(
            f"{API}/auth/register",
            json={"email": "altro@example.com", "password": "TestPass123!", "full_name": "Altro"},
        ).json()["access_token"]

        r = modifica(
            test_client, {"Authorization": f"Bearer {altro}"}, m["id"], amount=1
        )

        assert r.status_code == 404

    def test_un_movimento_importato_e_modificato_non_torna(self, test_client, auth_headers):
        corrente = conti(test_client, auth_headers)["accounts"][0]["id"]
        risparmio = crea_conto(test_client, auth_headers, "Risparmio")
        riga = {"date": str(date.today()), "amount": 150.0, "merchant": "GIROCONTO DA RISPARMIO"}
        importa = lambda: test_client.post(
            f"{API}/transactions/import",
            json={"account_id": corrente, "rows": [riga]},
            headers=auth_headers,
        ).json()["data"]
        importa()
        m = test_client.get(f"{API}/transactions/", headers=auth_headers).json()["data"][
            "transactions"
        ][0]

        # L'entrata era in realtà un trasferimento dal risparmio: il
        # movimento passa sul conto di partenza.
        modifica(
            test_client, auth_headers, m["id"], transaction_type="transfer",
            account_id=risparmio, transfer_account_id=corrente,
        )
        esito = importa()

        assert esito["imported"] == 0
        assert esito["skipped_duplicates"] == 1


class TestDataDiInizio:
    def test_un_movimento_prima_del_limite_si_rifiuta(self, test_client, auth_headers):
        r = test_client.post(
            f"{API}/transactions/",
            json={
                "merchant": "Troppo vecchio",
                "amount": 10,
                "date": str(settings.movimenti_dal - timedelta(days=1)),
                "auto_categorize": False,
            },
            headers=auth_headers,
        )
        assert r.status_code == 400
        assert "1 agosto 2026" in r.json()["detail"]

    def test_il_primo_giorno_si_accetta(self, test_client, auth_headers):
        r = test_client.post(
            f"{API}/transactions/",
            json={
                "merchant": "Primo giorno",
                "amount": 10,
                "date": str(settings.movimenti_dal),
                "auto_categorize": False,
            },
            headers=auth_headers,
        )
        assert r.status_code == 200, r.text

    def test_non_si_sposta_prima_del_limite(self, test_client, auth_headers):
        m = crea(test_client, auth_headers)
        r = modifica(
            test_client, auth_headers, m["id"],
            date=str(settings.movimenti_dal - timedelta(days=1)),
        )
        assert r.status_code == 400

    def test_l_import_scarta_le_righe_vecchie(self, test_client, auth_headers):
        conto = conti(test_client, auth_headers)["accounts"][0]["id"]
        r = test_client.post(
            f"{API}/transactions/import",
            json={
                "account_id": conto,
                "rows": [
                    {"date": str(settings.movimenti_dal - timedelta(days=3)),
                     "amount": -20, "merchant": "LUGLIO"},
                    {"date": str(settings.movimenti_dal), "amount": -30, "merchant": "AGOSTO"},
                ],
            },
            headers=auth_headers,
        )
        esito = r.json()["data"]
        assert esito["imported"] == 1
        assert esito["skipped_before_start"] == 1


class TestFiltroCategoria:
    def test_solo_i_movimenti_della_categoria(self, test_client, auth_headers):
        spesa = categoria(test_client, auth_headers, "expense")
        dentro = crea(test_client, auth_headers, nome="Dentro")
        modifica(test_client, auth_headers, dentro["id"], category_id=spesa["id"])
        crea(test_client, auth_headers, nome="Fuori")

        r = test_client.get(
            f"{API}/transactions/?category_id={spesa['id']}", headers=auth_headers
        )

        nomi = [t["merchant"] for t in r.json()["data"]["transactions"]]
        assert nomi == ["Dentro"]

    def test_none_sono_quelli_senza_categoria_esclusi_i_trasferimenti(
        self, test_client, auth_headers
    ):
        corrente = conti(test_client, auth_headers)["accounts"][0]["id"]
        risparmio = crea_conto(test_client, auth_headers, "Risparmio")
        crea(test_client, auth_headers, nome="Da sistemare")
        crea(
            test_client, auth_headers, nome="Giroconto", tipo="transfer",
            account_id=corrente, transfer_account_id=risparmio,
        )

        r = test_client.get(f"{API}/transactions/?category_id=none", headers=auth_headers)

        nomi = [t["merchant"] for t in r.json()["data"]["transactions"]]
        assert nomi == ["Da sistemare"]

    def test_con_le_date_restringe_il_periodo(self, test_client, auth_headers):
        spesa = categoria(test_client, auth_headers, "expense")
        m = crea(test_client, auth_headers, nome="Oggi")
        modifica(test_client, auth_headers, m["id"], category_id=spesa["id"])
        domani = date.today() + timedelta(days=1)

        r = test_client.get(
            f"{API}/transactions/?category_id={spesa['id']}&start_date={domani}",
            headers=auth_headers,
        )

        assert r.json()["data"]["transactions"] == []
