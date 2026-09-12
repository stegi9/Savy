"""
Conti multipli: saldi, trasferimenti e filtri.

Il punto delicato è che il saldo non è memorizzato ma ricalcolato a ogni
lettura. Questi test verificano che il calcolo sia giusto in tutti i casi in
cui è facile sbagliarlo, a partire dai trasferimenti, che incidono su due
conti con segno opposto e non devono figurare fra le spese.
"""
from datetime import date

import pytest


def crea_conto(client, headers, nome, saldo=0.0, tipo="checking"):
    r = client.post(
        "/api/v1/accounts",
        json={"name": nome, "account_type": tipo, "initial_balance": saldo},
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()


def elenco(client, headers, archiviati=False):
    r = client.get(
        f"/api/v1/accounts?include_archived={str(archiviati).lower()}", headers=headers
    )
    assert r.status_code == 200, r.text
    return r.json()


def movimento(client, headers, conto, importo, tipo="expense", verso=None, nome="Prova"):
    corpo = {
        "merchant": nome,
        "amount": importo,
        "transaction_type": tipo,
        # Data di oggi: con una data fissa nel passato i movimenti cadrebbero
        # fuori dal periodo dei report mensili, e i test passerebbero senza
        # verificare nulla.
        "date": str(date.today()),
        "auto_categorize": False,
        "account_id": conto,
    }
    if verso:
        corpo["transfer_account_id"] = verso
    return client.post("/api/v1/transactions/", json=corpo, headers=headers)


class TestConto:
    def test_alla_prima_apertura_esiste_gia_un_conto(self, test_client, auth_headers):
        # Senza, la prima spesa non avrebbe dove andare e l'utente vedrebbe
        # un errore prima ancora di sapere che esistono i conti.
        dati = elenco(test_client, auth_headers)
        assert len(dati["accounts"]) == 1
        assert dati["accounts"][0]["name"] == "Conto principale"

    def test_conti_nuovi_ricevono_colori_diversi(self, test_client, auth_headers):
        a = crea_conto(test_client, auth_headers, "Revolut")
        b = crea_conto(test_client, auth_headers, "Contanti", tipo="cash")
        assert a["color"] != b["color"], "due conti nuovi hanno lo stesso colore"

    def test_l_icona_segue_il_tipo(self, test_client, auth_headers):
        contanti = crea_conto(test_client, auth_headers, "Portafoglio", tipo="cash")
        assert contanti["icon"] == "payments"

    def test_un_tipo_inventato_viene_rifiutato(self, test_client, auth_headers):
        r = test_client.post(
            "/api/v1/accounts",
            json={"name": "Strano", "account_type": "criptovaluta"},
            headers=auth_headers,
        )
        assert r.status_code == 422


class TestSaldi:
    def test_il_saldo_parte_da_quello_iniziale(self, test_client, auth_headers):
        conto = crea_conto(test_client, auth_headers, "Risparmi", saldo=1000.0)
        assert conto["current_balance"] == 1000.0

    def test_le_spese_scalano_e_le_entrate_sommano(self, test_client, auth_headers):
        conto = crea_conto(test_client, auth_headers, "Corrente", saldo=500.0)
        movimento(test_client, auth_headers, conto["id"], 120.0, "expense")
        movimento(test_client, auth_headers, conto["id"], 50.0, "income")

        aggiornato = next(
            c for c in elenco(test_client, auth_headers)["accounts"] if c["id"] == conto["id"]
        )
        assert aggiornato["current_balance"] == 430.0  # 500 − 120 + 50

    def test_il_totale_somma_i_conti(self, test_client, auth_headers):
        crea_conto(test_client, auth_headers, "Uno", saldo=300.0)
        crea_conto(test_client, auth_headers, "Due", saldo=200.0)
        # Più il conto predefinito, che parte da zero.
        assert elenco(test_client, auth_headers)["total_balance"] == 500.0

    def test_il_saldo_torna_indietro_cancellando_un_movimento(self, test_client, auth_headers):
        conto = crea_conto(test_client, auth_headers, "Corrente", saldo=100.0)
        creata = movimento(test_client, auth_headers, conto["id"], 40.0, "expense")
        tx_id = creata.json()["data"]["id"]

        test_client.delete(f"/api/v1/transactions/{tx_id}", headers=auth_headers)

        aggiornato = next(
            c for c in elenco(test_client, auth_headers)["accounts"] if c["id"] == conto["id"]
        )
        # Ricalcolato dai movimenti: non può restare uno scarto come
        # accadrebbe con un contatore aggiornato a mano.
        assert aggiornato["current_balance"] == 100.0


class TestTrasferimenti:
    def test_i_soldi_passano_da_un_conto_all_altro(self, test_client, auth_headers):
        da = crea_conto(test_client, auth_headers, "Corrente", saldo=1000.0)
        a = crea_conto(test_client, auth_headers, "Revolut", saldo=0.0)

        r = movimento(test_client, auth_headers, da["id"], 250.0, "transfer", verso=a["id"])
        assert r.status_code == 200, r.text

        conti = {c["id"]: c for c in elenco(test_client, auth_headers)["accounts"]}
        assert conti[da["id"]]["current_balance"] == 750.0
        assert conti[a["id"]]["current_balance"] == 250.0

    def test_un_trasferimento_non_cambia_il_patrimonio(self, test_client, auth_headers):
        da = crea_conto(test_client, auth_headers, "Corrente", saldo=800.0)
        a = crea_conto(test_client, auth_headers, "Risparmi", saldo=200.0)
        prima = elenco(test_client, auth_headers)["total_balance"]

        movimento(test_client, auth_headers, da["id"], 300.0, "transfer", verso=a["id"])

        assert elenco(test_client, auth_headers)["total_balance"] == prima, (
            "spostare soldi fra conti propri ha cambiato il patrimonio totale"
        )

    def test_un_trasferimento_non_e_una_spesa(self, test_client, auth_headers):
        """
        È l'errore che rende inutili le statistiche: se un giroconto figura
        fra le uscite, il report dice che hai speso soldi che hai solo
        spostato.
        """
        da = crea_conto(test_client, auth_headers, "Corrente", saldo=1000.0)
        a = crea_conto(test_client, auth_headers, "Revolut", saldo=0.0)

        movimento(test_client, auth_headers, da["id"], 400.0, "transfer", verso=a["id"])

        report = test_client.post(
            "/api/v1/reports/spending", json={"period": "monthly"}, headers=auth_headers
        )
        assert report.status_code == 200, report.text
        assert report.json()["data"]["total_spent"] == 0.0

    def test_compare_nell_elenco_di_entrambi_i_conti(self, test_client, auth_headers):
        da = crea_conto(test_client, auth_headers, "Corrente", saldo=500.0)
        a = crea_conto(test_client, auth_headers, "Revolut", saldo=0.0)
        movimento(
            test_client, auth_headers, da["id"], 100.0, "transfer",
            verso=a["id"], nome="Ricarica Revolut",
        )

        for conto in (da["id"], a["id"]):
            risposta = test_client.get(
                f"/api/v1/transactions/?account_id={conto}", headers=auth_headers
            )
            assert "Ricarica Revolut" in risposta.text, (
                f"il trasferimento non compare sul conto {conto}"
            )

    def test_senza_destinazione_viene_rifiutato(self, test_client, auth_headers):
        conto = elenco(test_client, auth_headers)["accounts"][0]
        r = movimento(test_client, auth_headers, conto["id"], 50.0, "transfer")
        assert r.status_code == 400

    def test_verso_se_stesso_viene_rifiutato(self, test_client, auth_headers):
        conto = elenco(test_client, auth_headers)["accounts"][0]
        r = movimento(
            test_client, auth_headers, conto["id"], 50.0, "transfer", verso=conto["id"]
        )
        assert r.status_code == 400


class TestFiltri:
    def test_la_lista_mostra_solo_il_conto_scelto(self, test_client, auth_headers):
        uno = crea_conto(test_client, auth_headers, "Primo")
        due = crea_conto(test_client, auth_headers, "Secondo")
        movimento(test_client, auth_headers, uno["id"], 10.0, nome="Spesa sul primo")
        movimento(test_client, auth_headers, due["id"], 20.0, nome="Spesa sul secondo")

        solo_uno = test_client.get(
            f"/api/v1/transactions/?account_id={uno['id']}", headers=auth_headers
        ).text
        assert "Spesa sul primo" in solo_uno
        assert "Spesa sul secondo" not in solo_uno

    def test_il_report_si_restringe_al_conto(self, test_client, auth_headers):
        uno = crea_conto(test_client, auth_headers, "Primo")
        due = crea_conto(test_client, auth_headers, "Secondo")
        movimento(test_client, auth_headers, uno["id"], 100.0)
        movimento(test_client, auth_headers, due["id"], 70.0)

        insieme = test_client.post(
            "/api/v1/reports/spending", json={"period": "monthly"}, headers=auth_headers
        ).json()["data"]["total_spent"]
        solo_uno = test_client.post(
            "/api/v1/reports/spending",
            json={"period": "monthly", "account_id": uno["id"]},
            headers=auth_headers,
        ).json()["data"]["total_spent"]

        assert insieme == 170.0
        assert solo_uno == 100.0


class TestArchiviazione:
    def test_un_conto_con_movimenti_non_si_elimina(self, test_client, auth_headers):
        conto = crea_conto(test_client, auth_headers, "Usato")
        movimento(test_client, auth_headers, conto["id"], 15.0)

        r = test_client.delete(f"/api/v1/accounts/{conto['id']}", headers=auth_headers)
        assert r.status_code == 409
        # Il messaggio deve dire cosa fare, non solo che non si può.
        assert "rchivia" in r.json()["detail"]

    def test_un_conto_vuoto_si_elimina(self, test_client, auth_headers):
        conto = crea_conto(test_client, auth_headers, "Mai usato")
        r = test_client.delete(f"/api/v1/accounts/{conto['id']}", headers=auth_headers)
        assert r.status_code == 204

    def test_non_si_puo_restare_senza_conti(self, test_client, auth_headers):
        unico = elenco(test_client, auth_headers)["accounts"][0]
        r = test_client.post(
            f"/api/v1/accounts/{unico['id']}/archive?archived=true", headers=auth_headers
        )
        assert r.status_code == 409

    def test_un_conto_archiviato_esce_dal_totale(self, test_client, auth_headers):
        crea_conto(test_client, auth_headers, "Attivo", saldo=100.0)
        chiuso = crea_conto(test_client, auth_headers, "Chiuso", saldo=50.0)
        assert elenco(test_client, auth_headers)["total_balance"] == 150.0

        test_client.post(
            f"/api/v1/accounts/{chiuso['id']}/archive?archived=true", headers=auth_headers
        )

        dati = elenco(test_client, auth_headers)
        # Sparisce dall'elenco e dal patrimonio, ma resta consultabile.
        assert dati["total_balance"] == 100.0
        assert all(c["id"] != chiuso["id"] for c in dati["accounts"])
        assert any(
            c["id"] == chiuso["id"]
            for c in elenco(test_client, auth_headers, archiviati=True)["accounts"]
        )
