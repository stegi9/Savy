"""
Sessioni per dispositivo: accessi paralleli, rinnovo, revoca.
"""
from datetime import datetime, timedelta

from models.refresh_token import RefreshToken
from models.user import User
from utils.security import create_refresh_token

EMAIL = "sessioni@example.com"
PASSWORD = "TestPass123!"


def _registra(client):
    r = client.post(
        "/api/v1/auth/register",
        json={"email": EMAIL, "password": PASSWORD, "full_name": "Sessioni", "device_name": "Android"},
    )
    assert r.status_code == 201, r.text
    return r.json()


def _accedi(client, device):
    r = client.post(
        "/api/v1/auth/login",
        json={"email": EMAIL, "password": PASSWORD, "device_name": device},
    )
    assert r.status_code == 200, r.text
    return r.json()


def _rinnova(client, refresh):
    return client.post("/api/v1/auth/refresh", json={"refresh_token": refresh})


def _sessioni(client, access, refresh=None):
    headers = {"Authorization": f"Bearer {access}"}
    if refresh:
        headers["X-Refresh-Token"] = refresh
    r = client.get("/api/v1/auth/sessions", headers=headers)
    assert r.status_code == 200, r.text
    return r.json()


def test_accedere_da_un_secondo_dispositivo_non_disconnette_il_primo(test_client):
    telefono = _registra(test_client)
    web = _accedi(test_client, "Web")

    assert telefono["refresh_token"] != web["refresh_token"]
    assert _rinnova(test_client, telefono["refresh_token"]).status_code == 200
    assert _rinnova(test_client, web["refresh_token"]).status_code == 200


def test_elenco_con_sessione_corrente(test_client):
    telefono = _registra(test_client)
    _accedi(test_client, "Web")

    elenco = _sessioni(test_client, telefono["access_token"], telefono["refresh_token"])
    assert [(s["device_name"], s["current"]) for s in elenco] == [("Web", False), ("Android", True)]


def test_logout_chiude_solo_questa_sessione(test_client):
    telefono = _registra(test_client)
    web = _accedi(test_client, "Web")

    r = test_client.post(
        "/api/v1/auth/logout",
        json={"refresh_token": web["refresh_token"]},
        headers={"Authorization": f"Bearer {web['access_token']}"},
    )
    assert r.status_code == 204
    assert _rinnova(test_client, web["refresh_token"]).status_code == 401
    assert _rinnova(test_client, telefono["refresh_token"]).status_code == 200
    assert [s["device_name"] for s in _sessioni(test_client, telefono["access_token"])] == ["Android"]


def test_revoca_di_una_sessione_per_id(test_client):
    telefono = _registra(test_client)
    web = _accedi(test_client, "Web")
    id_web = next(s["id"] for s in _sessioni(test_client, telefono["access_token"]) if s["device_name"] == "Web")

    r = test_client.delete(
        f"/api/v1/auth/sessions/{id_web}",
        headers={"Authorization": f"Bearer {telefono['access_token']}"},
    )
    assert r.status_code == 204
    assert _rinnova(test_client, web["refresh_token"]).status_code == 401
    # Una seconda volta non esiste più.
    assert test_client.delete(
        f"/api/v1/auth/sessions/{id_web}",
        headers={"Authorization": f"Bearer {telefono['access_token']}"},
    ).status_code == 404


def test_revoca_di_tutte_le_altre(test_client):
    telefono = _registra(test_client)
    web = _accedi(test_client, "Web")
    tablet = _accedi(test_client, "iPad")

    r = test_client.delete(
        "/api/v1/auth/sessions",
        headers={"Authorization": f"Bearer {telefono['access_token']}",
                 "X-Refresh-Token": telefono["refresh_token"]},
    )
    assert r.status_code == 204
    assert _rinnova(test_client, telefono["refresh_token"]).status_code == 200
    assert _rinnova(test_client, web["refresh_token"]).status_code == 401
    assert _rinnova(test_client, tablet["refresh_token"]).status_code == 401


def test_non_si_revoca_la_sessione_di_un_altro(test_client):
    telefono = _registra(test_client)
    r = test_client.post(
        "/api/v1/auth/register",
        json={"email": "altro@example.com", "password": PASSWORD, "full_name": "Altro"},
    )
    altro = r.json()
    id_mia = _sessioni(test_client, telefono["access_token"])[0]["id"]
    assert test_client.delete(
        f"/api/v1/auth/sessions/{id_mia}",
        headers={"Authorization": f"Bearer {altro['access_token']}"},
    ).status_code == 404
    assert _rinnova(test_client, telefono["refresh_token"]).status_code == 200


def test_token_inventato_o_scaduto(test_client, db_session):
    _registra(test_client)
    assert _rinnova(test_client, "non.un.token").status_code == 401

    user = db_session.query(User).filter(User.email == EMAIL).first()
    token, _ = create_refresh_token(data={"sub": user.id})
    db_session.add(RefreshToken(
        token=token, user_id=user.id,
        expires_at=datetime.utcnow() - timedelta(days=1), device_name="Vecchia",
    ))
    db_session.commit()
    assert _rinnova(test_client, token).status_code == 401
    # Le sessioni scadute non compaiono nell'elenco.
    access = _accedi(test_client, "Web")["access_token"]
    assert "Vecchia" not in [s["device_name"] for s in _sessioni(test_client, access)]


def test_il_token_della_versione_precedente_viene_adottato(test_client, db_session):
    """Chi aveva già effettuato l'accesso non deve rifare il login."""
    _registra(test_client)
    user = db_session.query(User).filter(User.email == EMAIL).first()
    token, scadenza = create_refresh_token(data={"sub": user.id})
    user.refresh_token = token
    user.refresh_token_expires = scadenza
    db_session.commit()

    assert _rinnova(test_client, token).status_code == 200
    db_session.refresh(user)
    assert user.refresh_token is None
    access = _accedi(test_client, "Web")["access_token"]
    assert "Sessione precedente" in [s["device_name"] for s in _sessioni(test_client, access)]
