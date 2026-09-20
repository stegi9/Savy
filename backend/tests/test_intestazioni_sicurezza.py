"""
Le intestazioni di sicurezza delle risposte.

Sono le otto segnalazioni che la scansione di ZAP lasciava aperte. Nessuna
era un buco — su una risposta JSON letta da un'app queste intestazioni non
cambiano niente — ma sulle due pagine HTML del ritorno dalla banca contano
davvero, perché lì ci arriva un browser qualunque.

Metà di questi test non verifica che un'intestazione ci sia: verifica che
*non* ci sia dove romperebbe qualcosa. Sono i casi in cui è facile
esagerare, e in cui l'errore non si vedrebbe in un test di funzionalità ma
solo il giorno in cui la PWA smette di caricare.
"""
import pytest


class TestSuOgniRisposta:
    def test_il_tipo_dichiarato_non_si_discute(self, test_client, auth_headers):
        r = test_client.get("/api/v1/accounts", headers=auth_headers)
        assert r.headers["X-Content-Type-Options"] == "nosniff"

    def test_l_indirizzo_di_provenienza_non_esce(self, test_client, auth_headers):
        """
        Gli URL di Savy contengono identificativi di movimenti e di
        collegamenti bancari: non devono finire nei log di terzi.
        """
        r = test_client.get("/api/v1/accounts", headers=auth_headers)
        assert r.headers["Referrer-Policy"] == "no-referrer"

    def test_le_funzioni_del_dispositivo_sono_tutte_chiuse(self, test_client):
        r = test_client.get("/health")
        politica = r.headers["Permissions-Policy"]
        for funzione in ("camera", "geolocation", "microphone", "payment"):
            assert f"{funzione}=()" in politica, f"{funzione} non è chiusa"

    def test_anche_le_risposte_di_errore_le_hanno(self, test_client):
        """
        Un 401 esce da un gestore diverso da quello delle risposte buone:
        è il punto in cui è facile che le intestazioni si perdano.
        """
        r = test_client.get("/api/v1/accounts")
        assert r.status_code == 401
        assert r.headers["X-Content-Type-Options"] == "nosniff"


class TestQuelloCheNonDeveEsserci:
    def test_la_risorsa_resta_leggibile_da_un_altro_dominio(
        self, test_client, auth_headers
    ):
        """
        Il test che protegge la PWA.

        La PWA sta su un dominio e l'API su un altro. Con
        Cross-Origin-Resource-Policy impostata a `same-site` — che a
        leggerla sembra la scelta più prudente — il browser rifiuterebbe
        ogni risposta e l'app smetterebbe di funzionare sul web, mentre
        continuerebbe ad andare su Android: un guasto che si scopre tardi
        e da cui è difficile risalire.
        """
        r = test_client.get("/api/v1/accounts", headers=auth_headers)
        assert r.headers["Cross-Origin-Resource-Policy"] == "cross-origin"

    def test_niente_csp_sulle_risposte_json(self, test_client, auth_headers):
        """
        Una CSP su una risposta JSON non difende niente, e `default-src
        'none'` applicata per sbaglio a ciò che il browser scarica crea
        solo problemi da diagnosticare.
        """
        r = test_client.get("/api/v1/accounts", headers=auth_headers)
        assert "Content-Security-Policy" not in r.headers

    def test_la_documentazione_interattiva_resta_usabile(self, test_client):
        """
        /docs carica JavaScript e fogli di stile da una CDN: con la CSP
        stretta la pagina si aprirebbe bianca, senza un errore che spieghi
        perché.
        """
        r = test_client.get("/docs")
        assert r.status_code == 200
        assert "Content-Security-Policy" not in r.headers
        # Le intestazioni innocue restano comunque.
        assert r.headers["X-Content-Type-Options"] == "nosniff"

    def test_in_sviluppo_non_si_pretende_https(self, test_client):
        """
        HSTS su localhost renderebbe l'ambiente di sviluppo irraggiungibile
        per un anno, anche dopo aver tolto l'intestazione: il browser se lo
        ricorda per conto suo.
        """
        r = test_client.get("/health")
        assert "Strict-Transport-Security" not in r.headers

    def test_ma_in_produzione_si(self):
        """
        Il rovescio del test sopra: con i secondi configurati
        l'intestazione esce. Senza, l'esclusione in sviluppo sarebbe
        indistinguibile da un'intestazione che non viene mandata mai.
        """
        from fastapi import FastAPI
        from fastapi.testclient import TestClient

        from utils.security_headers import SecurityHeadersMiddleware

        app = FastAPI()
        app.add_middleware(SecurityHeadersMiddleware, hsts_seconds=31_536_000)

        @app.get("/prova")
        async def prova():
            return {"ok": True}

        r = TestClient(app).get("/prova")
        assert r.headers["Strict-Transport-Security"] == (
            "max-age=31536000; includeSubDomains"
        )


class TestPagineDellaBanca:
    """
    Il ritorno dall'autorizzazione: le uniche due pagine HTML di Savy, e le
    uniche dove queste intestazioni servono davvero.
    """

    @pytest.fixture
    def pagina(self, test_client):
        # Uno stato che non esiste: la pagina risponde comunque, ed è
        # quella che ci interessa guardare.
        r = test_client.get("/api/v1/bank/callback?state=inesistente")
        assert r.status_code == 200, r.text
        assert r.headers["content-type"].startswith("text/html")
        return r

    def test_non_si_puo_incorniciare(self, pagina):
        """
        Dentro un iframe su un sito altrui, questa pagina direbbe a un
        utente «la banca ha dato il consenso» in un contesto che non
        controlliamo.
        """
        assert pagina.headers["X-Frame-Options"] == "DENY"
        assert "frame-ancestors 'none'" in pagina.headers["Content-Security-Policy"]

    def test_la_csp_chiude_tutto_tranne_lo_stile(self, pagina):
        csp = pagina.headers["Content-Security-Policy"]
        assert "default-src 'none'" in csp
        # L'unica concessione è l'impronta dello stile che ci mettiamo noi,
        # non gli stili in linea in generale.
        assert "style-src 'sha256-" in csp
        assert "unsafe-inline" not in csp, (
            "'unsafe-inline' autorizzerebbe qualunque stile la pagina si "
            "ritrovasse dentro, che è il contrario di quello che serve"
        )
        # Nessuno script, da nessuna parte.
        assert "script-src" not in csp, (
            "una direttiva script-src qui aprirebbe una porta che "
            "default-src 'none' tiene chiusa"
        )

    def test_l_impronta_corrisponde_allo_stile_servito(self, pagina):
        """
        Il test che tiene insieme le due metà.

        Il browser calcola lo SHA-256 del contenuto del tag <style> esatto,
        byte per byte, e lo confronta con quello dichiarato nella CSP. Se
        qualcuno ritocca il CSS della pagina senza passare da
        utils/pagina_ritorno, le due cose si allontanano e la pagina arriva
        senza stile — e non c'è nessun errore che lo dica, si vede solo
        guardandola. Qui invece si vede subito.
        """
        import base64
        import hashlib
        import re

        stile = re.search(r"<style>(.*?)</style>", pagina.text, re.DOTALL)
        assert stile is not None, "la pagina non ha più un blocco <style>"

        atteso = base64.b64encode(
            hashlib.sha256(stile.group(1).encode("utf-8")).digest()
        ).decode("ascii")

        csp = pagina.headers["Content-Security-Policy"]
        assert f"'sha256-{atteso}'" in csp, (
            "l'impronta dichiarata nella CSP non è quella dello stile che la "
            "pagina serve davvero: il browser scarterebbe il foglio di stile "
            "e la pagina del ritorno dalla banca arriverebbe nuda"
        )

    def test_la_finestra_non_resta_legata_a_chi_l_ha_aperta(self, pagina):
        assert pagina.headers["Cross-Origin-Opener-Policy"] == "same-origin"

    def test_la_pagina_non_perde_il_suo_contenuto(self, pagina):
        """
        Le intestazioni non devono aver cambiato quello che l'utente legge.
        """
        assert "Savy" in pagina.text
        assert "<style>" in pagina.text
