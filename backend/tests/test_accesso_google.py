"""
Accesso con Google, contro un Google finto.

Il finto risponde come quello vero sul solo endpoint che ci interessa —
lo scambio del codice con il token d'identità — e permette di cambiare
cosa dichiara: indirizzo verificato o no, «sub» diverso, errore. Sono i
casi in cui sbagliare significa consegnare un account a chi non è suo.
"""
import time
from datetime import datetime, timedelta

import httpx
import jwt
import pytest

import services.google_oauth as google
from config import settings
from models.google_auth import GoogleAuthRequest
from models.user import User

CLIENT_ID = "client-di-prova.apps.googleusercontent.com"
RITORNO = "http://testserver/api/v1/auth/google/callback"


@pytest.fixture
def google_configurato(monkeypatch):
    monkeypatch.setattr(settings, "google_client_id", CLIENT_ID)
    monkeypatch.setattr(settings, "google_client_secret", "segreto-di-prova")


def _id_token(sub="google-123", email="mario@example.com", verificata=True,
              nome="Mario Rossi", aud=CLIENT_ID, scaduto=False):
    payload = {
        "sub": sub,
        "email": email,
        "email_verified": verificata,
        "name": nome,
        "aud": aud,
        "iss": "https://accounts.google.com",
        "exp": int(time.time()) + (-60 if scaduto else 600),
    }
    return jwt.encode(payload, "non-conta-la-firma", algorithm="HS256")


@pytest.fixture
def finto_google(monkeypatch, google_configurato):
    """Il server dei token di Google, sostituibile caso per caso."""
    stato = {"id_token": _id_token(), "status": 200, "chiamate": []}

    def gestore(request: httpx.Request) -> httpx.Response:
        stato["chiamate"].append(dict(httpx.QueryParams(request.content.decode())))
        if stato["status"] != 200:
            return httpx.Response(stato["status"], json={"error": "invalid_grant"})
        return httpx.Response(200, json={"id_token": stato["id_token"]})

    monkeypatch.setattr(google, "transport", httpx.MockTransport(gestore))
    return stato


def _avvia(test_client):
    risposta = test_client.post("/api/v1/auth/google/start", json={"device_name": "Web"})
    assert risposta.status_code == 200, risposta.text
    return risposta.json()


def _entra(test_client, avvio):
    return test_client.post(
        "/api/v1/auth/google/session",
        json={"state": avvio["state"], "poll_token": avvio["poll_token"]},
    )


# ---------------------------------------------------------------------------
# Disponibilità
# ---------------------------------------------------------------------------


def test_senza_credenziali_il_pulsante_non_va_mostrato(test_client):
    risposta = test_client.get("/api/v1/auth/google/config")
    assert risposta.status_code == 200
    assert risposta.json() == {"enabled": False}


def test_senza_credenziali_non_si_parte(test_client):
    risposta = test_client.post("/api/v1/auth/google/start", json={})
    assert risposta.status_code == 503


def test_con_le_credenziali_il_pulsante_va_mostrato(test_client, google_configurato):
    assert test_client.get("/api/v1/auth/google/config").json() == {"enabled": True}


# ---------------------------------------------------------------------------
# Il giro completo
# ---------------------------------------------------------------------------


def test_avvio_manda_alla_pagina_di_google(test_client, google_configurato):
    avvio = _avvia(test_client)
    assert avvio["url"].startswith("https://accounts.google.com/o/oauth2/v2/auth?")
    assert f"client_id={CLIENT_ID}" in avvio["url"]
    assert "scope=openid+email+profile" in avvio["url"]
    # Il segreto non compare nell'indirizzo: è l'unica cosa che separa chi
    # ha iniziato l'accesso da chi vede passare lo state.
    assert avvio["poll_token"] not in avvio["url"]
    assert avvio["state"] in avvio["url"]


def test_primo_accesso_crea_l_utente(test_client, finto_google, db_session):
    avvio = _avvia(test_client)
    assert _entra(test_client, avvio).json() == {"status": "waiting"}

    ritorno = test_client.get(
        f"/api/v1/auth/google/callback?state={avvio['state']}&code=codice-1"
    )
    assert ritorno.status_code == 200
    assert "torna su Savy" in ritorno.text

    sessione = _entra(test_client, avvio)
    assert sessione.status_code == 200
    dati = sessione.json()
    assert dati["status"] == "ready"
    assert dati["access_token"] and dati["refresh_token"]

    utente = db_session.query(User).filter(User.email == "mario@example.com").first()
    assert utente is not None
    assert utente.google_sub == "google-123"
    assert utente.email_verified is True
    # Nessuna password inventata: la colonna resta vuota.
    assert utente.hashed_password is None


def test_l_utente_nuovo_nasce_con_categorie_e_un_conto(test_client, finto_google):
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
    token = _entra(test_client, avvio).json()["access_token"]
    intestazione = {"Authorization": f"Bearer {token}"}

    assert test_client.get("/api/v1/categories", headers=intestazione).json()
    conti = test_client.get("/api/v1/accounts", headers=intestazione).json()
    assert conti["accounts"], "senza un conto la prima spesa non avrebbe dove andare"


def test_il_secondo_accesso_ritrova_lo_stesso_utente(test_client, finto_google, db_session):
    for _ in range(2):
        avvio = _avvia(test_client)
        test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
        assert _entra(test_client, avvio).json()["status"] == "ready"

    assert db_session.query(User).filter(User.google_sub == "google-123").count() == 1


def test_email_cambiata_su_google_non_crea_un_doppione(
    test_client, finto_google, db_session
):
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
    _entra(test_client, avvio)

    # Stesso «sub», indirizzo nuovo: è la stessa persona.
    finto_google["id_token"] = _id_token(email="mario.rossi@example.com")
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
    assert _entra(test_client, avvio).json()["status"] == "ready"

    assert db_session.query(User).count() == 1
    assert db_session.query(User).first().email == "mario.rossi@example.com"


def test_google_si_collega_a_un_account_con_la_stessa_email(
    test_client, finto_google, db_session
):
    test_client.post(
        "/api/v1/auth/register",
        json={
            "email": "mario@example.com",
            "password": "TestPass123!",
            "full_name": "Mario",
        },
    )

    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
    assert _entra(test_client, avvio).json()["status"] == "ready"

    assert db_session.query(User).count() == 1
    utente = db_session.query(User).first()
    assert utente.google_sub == "google-123"
    # La password di prima continua a funzionare: chi si era registrato
    # così non deve scoprire di non poter più entrare.
    assert utente.hashed_password is not None
    accesso = test_client.post(
        "/api/v1/auth/login",
        json={"email": "mario@example.com", "password": "TestPass123!"},
    )
    assert accesso.status_code == 200


# ---------------------------------------------------------------------------
# Quello che non deve succedere
# ---------------------------------------------------------------------------


def test_email_non_verificata_non_prende_un_account_esistente(
    test_client, finto_google, db_session
):
    test_client.post(
        "/api/v1/auth/register",
        json={
            "email": "mario@example.com",
            "password": "TestPass123!",
            "full_name": "Mario",
        },
    )
    finto_google["id_token"] = _id_token(sub="altro-sub", verificata=False)

    avvio = _avvia(test_client)
    ritorno = test_client.get(
        f"/api/v1/auth/google/callback?state={avvio['state']}&code=c"
    )
    assert "non riuscito" in ritorno.text.lower()

    esito = _entra(test_client, avvio).json()
    assert esito["status"] == "error"
    assert db_session.query(User).first().google_sub is None


def test_email_non_verificata_non_crea_un_account(test_client, finto_google, db_session):
    finto_google["id_token"] = _id_token(verificata=False)
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")

    assert _entra(test_client, avvio).json()["status"] == "error"
    assert db_session.query(User).count() == 0


def test_un_token_per_un_altra_applicazione_viene_rifiutato(test_client, finto_google):
    finto_google["id_token"] = _id_token(aud="applicazione-di-qualcun-altro")
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")

    assert _entra(test_client, avvio).json()["status"] == "error"


def test_un_token_scaduto_viene_rifiutato(test_client, finto_google):
    finto_google["id_token"] = _id_token(scaduto=True)
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")

    assert _entra(test_client, avvio).json()["status"] == "error"


def test_lo_state_da_solo_non_basta_a_prendersi_la_sessione(test_client, finto_google):
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")

    rubato = test_client.post(
        "/api/v1/auth/google/session",
        json={"state": avvio["state"], "poll_token": "indovinato"},
    )
    assert rubato.status_code == 404
    # E l'accesso vero non è stato consumato dal tentativo.
    assert _entra(test_client, avvio).json()["status"] == "ready"


def test_la_sessione_si_ritira_una_volta_sola(test_client, finto_google):
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")

    assert _entra(test_client, avvio).json()["status"] == "ready"
    assert _entra(test_client, avvio).status_code == 404


def test_un_accesso_annullato_lo_dice(test_client, finto_google):
    avvio = _avvia(test_client)
    ritorno = test_client.get(
        f"/api/v1/auth/google/callback?state={avvio['state']}&error=access_denied"
    )
    assert "non riuscito" in ritorno.text.lower()
    assert _entra(test_client, avvio).json()["status"] == "error"


def test_google_che_rifiuta_il_codice_non_crea_niente(
    test_client, finto_google, db_session
):
    finto_google["status"] = 400
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")

    assert _entra(test_client, avvio).json()["status"] == "error"
    assert db_session.query(User).count() == 0


def test_un_ritorno_senza_accesso_in_corso_non_crolla(test_client, google_configurato):
    ritorno = test_client.get("/api/v1/auth/google/callback?state=inventato&code=c")
    assert ritorno.status_code == 200
    assert "non riconosciuto" in ritorno.text.lower()


def test_un_accesso_dimenticato_scade(test_client, finto_google, db_session):
    avvio = _avvia(test_client)
    attesa = db_session.get(GoogleAuthRequest, avvio["state"])
    attesa.created_at = datetime.utcnow() - timedelta(hours=2)
    db_session.commit()

    assert _entra(test_client, avvio).status_code == 404


def test_chi_entra_solo_con_google_non_entra_con_una_password(test_client, finto_google):
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
    _entra(test_client, avvio)

    risposta = test_client.post(
        "/api/v1/auth/login",
        json={"email": "mario@example.com", "password": "QualunqueCosa1!"},
    )
    assert risposta.status_code == 401


def test_l_app_sa_se_l_account_e_appena_nato(test_client, finto_google):
    # Serve all'app per aprire i primi passi solo a chi è appena arrivato.
    for atteso in (True, False):
        avvio = _avvia(test_client)
        test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
        assert _entra(test_client, avvio).json()["new_user"] is atteso


def test_collegarsi_a_un_account_esistente_non_e_un_account_nuovo(
    test_client, finto_google
):
    test_client.post(
        "/api/v1/auth/register",
        json={
            "email": "mario@example.com",
            "password": "TestPass123!",
            "full_name": "Mario",
        },
    )
    avvio = _avvia(test_client)
    test_client.get(f"/api/v1/auth/google/callback?state={avvio['state']}&code=c")
    assert _entra(test_client, avvio).json()["new_user"] is False
