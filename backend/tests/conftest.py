"""
Configurazione e fixture dei test.
"""
import itertools
import os

# Impostato prima di qualsiasi import dell'applicazione: la configurazione è
# un singleton costruito al momento dell'import, quindi cambiarla dopo non
# avrebbe effetto.
os.environ.setdefault("ENVIRONMENT", "test")
os.environ.setdefault("DATABASE_URL", "sqlite:///:memory:")
os.environ.setdefault("JWT_SECRET_KEY", "chiave-di-prova-non-usare-in-produzione")
os.environ.setdefault("RATE_LIMIT_ENABLED", "false")

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import create_engine
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from main import app
from db.database import Base, get_db
from utils.security import create_access_token

# Create in-memory SQLite database for testing
SQLALCHEMY_TEST_DATABASE_URL = "sqlite:///:memory:"

engine = create_engine(
    SQLALCHEMY_TEST_DATABASE_URL,
    connect_args={"check_same_thread": False},
    poolclass=StaticPool,
)
TestingSessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)


def override_get_db():
    """Override database dependency for tests."""
    try:
        db = TestingSessionLocal()
        yield db
    finally:
        db.close()


@pytest.fixture(scope="function")
def test_client():
    """Create test client with test database for each test function."""
    # Create tables
    Base.metadata.create_all(bind=engine)
    
    # Override dependency
    app.dependency_overrides[get_db] = override_get_db
    
    with TestClient(app) as client:
        yield client
    
    # Drop tables
    Base.metadata.drop_all(bind=engine)
    app.dependency_overrides.clear()


@pytest.fixture(scope="function")
def db_session(test_client):
    """Sessione sul database di prova, per preparare o ispezionare righe
    che l'API non espone. Dipende da test_client perché è lui a creare le
    tabelle."""
    db = TestingSessionLocal()
    try:
        yield db
    finally:
        db.close()


@pytest.fixture(scope="function")
def auth_headers(test_client):
    """Registra un utente e restituisce l'intestazione di autenticazione."""
    email = "test_user@example.com"
    # Deve soddisfare le regole di robustezza: maiuscola, minuscola, cifra e
    # carattere speciale. Una password debole qui faceva fallire la
    # registrazione in silenzio e ogni test a valle rispondeva 401.
    password = "TestPass123!"

    response = test_client.post(
        "/api/v1/auth/register",
        json={"email": email, "password": password, "full_name": "Test User"},
    )

    if response.status_code == 201:
        token = response.json()["access_token"]
    elif response.status_code in (400, 409):
        login = test_client.post(
            "/api/v1/auth/login", json={"email": email, "password": password}
        )
        assert login.status_code == 200, (
            f"login dell'utente di prova fallito: {login.status_code} {login.text}"
        )
        token = login.json()["access_token"]
    else:
        raise AssertionError(
            f"registrazione dell'utente di prova fallita: "
            f"{response.status_code} {response.text}"
        )

    assert token, "il backend non ha restituito un access token"
    return {"Authorization": f"Bearer {token}"}


@pytest.fixture(scope="function")
def crea_utente(test_client):
    """
    Registra un utente nuovo a ogni chiamata e ne restituisce l'intestazione.

    Serve ai test di autorizzazione, che hanno bisogno di due persone
    diverse nello stesso database per provare l'accesso incrociato. La
    password è la stessa per tutti: quello che cambia, e che conta, è
    l'utente a cui il token appartiene.
    """
    contatore = itertools.count(1)

    def _crea(nome: str | None = None) -> dict:
        etichetta = nome or f"utente{next(contatore)}"
        email = f"{etichetta}@example.com"
        password = "TestPass123!"
        risposta = test_client.post(
            "/api/v1/auth/register",
            json={"email": email, "password": password, "full_name": etichetta},
        )
        assert risposta.status_code == 201, (
            f"registrazione di {email} fallita: "
            f"{risposta.status_code} {risposta.text}"
        )
        return {"Authorization": f"Bearer {risposta.json()['access_token']}"}

    return _crea


@pytest.fixture(scope="function")
def utente_a(crea_utente):
    """Il proprietario dei dati, nei test di autorizzazione."""
    return crea_utente("alice")


@pytest.fixture(scope="function")
def utente_b(crea_utente):
    """L'estraneo che prova ad arrivarci."""
    return crea_utente("bruno")
