"""
Il limite di frequenza, e i due modi in cui non funzionava.

Il primo: `X-Forwarded-For` veniva letto dalla testa, cioè dal punto della
catena che scrive il chiamante. Bastava cambiare quel valore a ogni
richiesta per non incontrare mai il limite, e chi prova password a raffica
fa esattamente questo.

Il secondo: esisteva un limite solo, tarato su quante richieste fa una
schermata dell'app. Cento al minuto sono poche per un abuso di banda e
moltissime per chi tira a indovinare una password.

Questi test girano con il middleware costruito a mano invece che con
l'applicazione intera, perché nel resto della suite il limite è spento:
lasciarlo acceso farebbe fallire i test degli altri file, che arrivano
tutti dallo stesso indirizzo e saturerebbero la finestra.
"""
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from utils.rate_limit import RateLimitMiddleware


def applicazione(**limiti) -> TestClient:
    app = FastAPI()
    app.add_middleware(RateLimitMiddleware, **limiti)

    @app.get("/api/v1/qualcosa")
    async def qualcosa():
        return {"ok": True}

    @app.post("/api/v1/auth/login")
    async def login():
        return {"ok": True}

    return TestClient(app)


class TestIndirizzoDelChiamante:
    def test_non_ci_si_fida_della_testa_della_catena(self, monkeypatch):
        """
        Il caso che prima passava.

        Il client dichiara un indirizzo diverso a ogni richiesta. Tutte
        arrivano però dalla stessa connessione, e il proxy di cui ci
        fidiamo scrive il vero indirizzo in coda: è quello che conta.
        """
        monkeypatch.setattr("utils.rate_limit.settings.trusted_proxy_count", 1)
        client = applicazione(calls=3, period=60)

        esiti = []
        for i in range(6):
            r = client.get(
                "/api/v1/qualcosa",
                headers={"X-Forwarded-For": f"10.0.0.{i}, 203.0.113.9"},
            )
            esiti.append(r.status_code)

        assert 429 in esiti, (
            "cambiando la testa di X-Forwarded-For si è superato il limite "
            f"senza mai essere fermati: {esiti}"
        )
        assert esiti[:3] == [200, 200, 200], esiti

    def test_clienti_diversi_restano_distinti(self, monkeypatch):
        """
        Il controesempio: la correzione non deve mettere tutti nello stesso
        contatore, altrimenti un utente rumoroso blocca il servizio a tutti.
        """
        monkeypatch.setattr("utils.rate_limit.settings.trusted_proxy_count", 1)
        client = applicazione(calls=2, period=60)

        for _ in range(2):
            assert (
                client.get(
                    "/api/v1/qualcosa", headers={"X-Forwarded-For": "203.0.113.1"}
                ).status_code
                == 200
            )

        # Un altro indirizzo vero: ha il suo budget.
        r = client.get("/api/v1/qualcosa", headers={"X-Forwarded-For": "203.0.113.2"})
        assert r.status_code == 200, "clienti distinti condividono il contatore"

        # Il primo, invece, ha finito.
        r = client.get("/api/v1/qualcosa", headers={"X-Forwarded-For": "203.0.113.1"})
        assert r.status_code == 429

    def test_una_catena_piu_corta_del_previsto_non_viene_creduta(self, monkeypatch):
        """
        Due proxy dichiarati, uno solo nella catena: la richiesta non è
        arrivata da dove crediamo. Si usa l'indirizzo della connessione.
        """
        monkeypatch.setattr("utils.rate_limit.settings.trusted_proxy_count", 2)
        client = applicazione(calls=2, period=60)

        esiti = [
            client.get(
                "/api/v1/qualcosa", headers={"X-Forwarded-For": f"10.0.0.{i}"}
            ).status_code
            for i in range(4)
        ]
        assert 429 in esiti, (
            f"una catena più corta del previsto è stata creduta lo stesso: {esiti}"
        )

    def test_senza_proxy_le_intestazioni_non_valgono(self, monkeypatch):
        """Con trusted_proxy_count a 0 l'intestazione la scrive solo il client."""
        monkeypatch.setattr("utils.rate_limit.settings.trusted_proxy_count", 0)
        client = applicazione(calls=2, period=60)

        esiti = [
            client.get(
                "/api/v1/qualcosa", headers={"X-Forwarded-For": f"10.0.0.{i}"}
            ).status_code
            for i in range(4)
        ]
        assert 429 in esiti, f"senza proxy l'intestazione è stata creduta: {esiti}"


class TestLimiteSugliAccessi:
    def test_i_tentativi_di_accesso_finiscono_molto_prima(self, monkeypatch):
        monkeypatch.setattr("utils.rate_limit.settings.trusted_proxy_count", 0)
        client = applicazione(calls=1000, period=60, auth_calls=5, auth_period=300)

        esiti = [client.post("/api/v1/auth/login").status_code for _ in range(8)]
        assert esiti[:5] == [200] * 5, esiti
        assert esiti[5:] == [429] * 3, (
            f"il limite sugli accessi non si è applicato: {esiti}"
        )

    def test_il_limite_degli_accessi_non_consuma_quello_normale(self, monkeypatch):
        """
        I due contatori sono separati: chi sbaglia la password cinque volte
        deve poter continuare a usare l'app, non trovarsela bloccata.
        """
        monkeypatch.setattr("utils.rate_limit.settings.trusted_proxy_count", 0)
        client = applicazione(calls=10, period=60, auth_calls=3, auth_period=300)

        for _ in range(3):
            client.post("/api/v1/auth/login")
        assert client.post("/api/v1/auth/login").status_code == 429

        # Le schermate normali rispondono ancora.
        assert client.get("/api/v1/qualcosa").status_code == 200

    def test_la_risposta_dice_quanto_aspettare(self, monkeypatch):
        monkeypatch.setattr("utils.rate_limit.settings.trusted_proxy_count", 0)
        client = applicazione(calls=1000, period=60, auth_calls=1, auth_period=300)

        client.post("/api/v1/auth/login")
        r = client.post("/api/v1/auth/login")
        assert r.status_code == 429
        assert "Retry-After" in r.headers
        assert 0 < int(r.headers["Retry-After"]) <= 301
