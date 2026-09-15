"""
Verifica strutturale: ogni endpoint che tocca dati personali richiede
l'autenticazione, e la ricava dal token invece che da un parametro.

Serve perché il difetto si presenta in modo silenzioso: un endpoint scritto
senza `get_current_user` funziona benissimo in sviluppo, dove c'è un solo
utente, e diventa una falla solo quando le persone sono più di una. Un test
che enumera le rotte lo intercetta nel momento in cui viene scritto.
"""
import inspect
import re

import pytest

from main import app

# Rotte deliberatamente aperte, con il motivo per cui lo sono.
PUBBLICHE = {
    "/api/v1/auth/register": "chi si registra non ha ancora un account",
    "/api/v1/auth/login": "idem",
    "/api/v1/auth/refresh": "si autentica con il refresh token, non con l'access token",
    "/api/v1/auth/password-reset/request": "chi ha perso la password non può accedere",
    "/api/v1/auth/password-reset/confirm": "si autentica con il token ricevuto via email",
    "/api/v1/auth/verify-email": "idem",
    "/api/v1/auth/resend-verification": "serve prima di poter accedere",
    "/api/v1/ai/providers": "catalogo pubblico, non contiene dati né chiavi",
    "/api/v1/bank/callback": "ci arriva il browser rimandato dalla banca; il codice non serve senza la chiave dell'utente",
    "/health": "l'hosting lo interroga senza credenziali",
    "/health/detailed": "idem",
    "/": "informazioni sull'API",
}


def _rotte_applicative():
    """Rotte dell'applicazione, escluse quelle generate da FastAPI per i documenti."""
    escluse = {"/openapi.json", "/docs", "/docs/oauth2-redirect", "/redoc"}
    for rotta in app.routes:
        endpoint = getattr(rotta, "endpoint", None)
        percorso = getattr(rotta, "path", None)
        if endpoint is None or percorso in escluse:
            continue
        yield percorso, endpoint


def test_ogni_endpoint_privato_richiede_autenticazione():
    scoperti = []

    for percorso, endpoint in _rotte_applicative():
        if percorso in PUBBLICHE:
            continue
        sorgente = inspect.getsource(endpoint)
        if "get_current_user" not in sorgente:
            scoperti.append(f"{percorso} ({endpoint.__name__})")

    assert not scoperti, (
        "Questi endpoint non richiedono autenticazione e non sono fra quelli "
        "dichiarati pubblici:\n  " + "\n  ".join(scoperti) +
        "\n\nSe la rotta deve davvero essere aperta, aggiungila a PUBBLICHE "
        "insieme al motivo."
    )


def test_nessun_endpoint_accetta_l_identificativo_utente_dal_chiamante():
    """
    L'utente si ricava dal token, mai da un parametro.

    Accettare un user_id in query o nel corpo significa fidarsi di chi chiama:
    è esattamente il modo in cui /optimizations/leads permetteva di leggere i
    dati di chiunque conoscendone l'identificativo.
    """
    sospetti = []

    # account_id non è in questo elenco: è un filtro legittimo, perché viene
    # sempre incrociato con l'utente del token. Che quell'incrocio ci sia
    # davvero lo verifica il test successivo, provandolo sul campo invece di
    # dedurlo dal nome del parametro.
    for percorso, endpoint in _rotte_applicative():
        if percorso in PUBBLICHE:
            continue
        firma = inspect.signature(endpoint)
        for nome, parametro in firma.parameters.items():
            if nome in {"user_id", "userId", "owner_id"}:
                sospetti.append(f"{percorso} ({endpoint.__name__}) → parametro '{nome}'")

    assert not sospetti, (
        "Questi endpoint ricevono l'identificativo dell'utente dal chiamante "
        "invece che dal token:\n  " + "\n  ".join(sospetti)
    )


@pytest.mark.parametrize(
    "metodo,percorso",
    [
        ("get", "/api/v1/optimizations/leads"),
        ("get", "/api/v1/transactions/"),
        ("get", "/api/v1/categories"),
        ("get", "/api/v1/bills"),
        ("get", "/api/v1/auth/me"),
        ("post", "/api/v1/chat"),
    ],
)
def test_senza_token_si_riceve_401(test_client, metodo, percorso):
    """Controprova sul campo, oltre all'ispezione del codice."""
    risposta = getattr(test_client, metodo)(percorso)
    assert risposta.status_code == 401, (
        f"{metodo.upper()} {percorso} ha risposto {risposta.status_code} "
        f"invece di 401 senza credenziali"
    )


def test_un_utente_non_vede_i_dati_di_un_altro(test_client):
    """
    Due account separati non devono vedersi le transazioni a vicenda.

    È la promessa implicita di un'app con più utenti, e conviene verificarla
    con due account veri invece che fidarsi dei filtri nelle query.
    """
    def registra(email):
        r = test_client.post(
            "/api/v1/auth/register",
            json={"email": email, "password": "TestPass123!", "full_name": "Prova"},
        )
        assert r.status_code == 201, r.text
        return {"Authorization": f"Bearer {r.json()['access_token']}"}

    anna = registra("anna@example.com")
    marco = registra("marco@example.com")

    # Anna registra una spesa.
    creata = test_client.post(
        "/api/v1/transactions/",
        json={
            "merchant": "Spesa riservata di Anna",
            "amount": 42.0,
            "transaction_type": "expense",
            "date": "2026-09-10",
            "auto_categorize": False,
        },
        headers=anna,
    )
    assert creata.status_code == 200, creata.text

    # Marco non deve vederla.
    sue = test_client.get("/api/v1/transactions/", headers=marco)
    assert sue.status_code == 200
    testo = sue.text
    assert "Anna" not in testo, "un utente vede le transazioni di un altro"


def test_il_filtro_per_conto_non_espone_i_conti_altrui(test_client):
    """
    Passare l'identificativo del conto di un altro non deve mostrare nulla.

    Il filtro per conto è comodo e necessario, ma sarebbe una falla se
    bastasse indovinare un identificativo per leggere i movimenti di
    qualcun altro. Qui si prova con due account veri.
    """
    def registra(email):
        r = test_client.post(
            "/api/v1/auth/register",
            json={"email": email, "password": "TestPass123!", "full_name": "Prova"},
        )
        assert r.status_code == 201, r.text
        return {"Authorization": f"Bearer {r.json()['access_token']}"}

    anna = registra("anna.conti@example.com")
    marco = registra("marco.conti@example.com")

    conto_di_anna = test_client.get("/api/v1/accounts", headers=anna).json()["accounts"][0]

    test_client.post(
        "/api/v1/transactions/",
        json={
            "merchant": "Spesa privata di Anna",
            "amount": 99.0,
            "transaction_type": "expense",
            "date": "2026-09-10",
            "auto_categorize": False,
            "account_id": conto_di_anna["id"],
        },
        headers=anna,
    )

    # Marco conosce l'identificativo del conto di Anna e prova a usarlo.
    risposta = test_client.get(
        f"/api/v1/transactions/?account_id={conto_di_anna['id']}", headers=marco
    )
    assert risposta.status_code == 200
    assert "Anna" not in risposta.text, (
        "il filtro per conto permette di leggere i movimenti di un altro utente"
    )

    # E non deve nemmeno poterci registrare sopra una spesa.
    tentativo = test_client.post(
        "/api/v1/transactions/",
        json={
            "merchant": "Intrusione",
            "amount": 5.0,
            "transaction_type": "expense",
            "date": "2026-09-10",
            "auto_categorize": False,
            "account_id": conto_di_anna["id"],
        },
        headers=marco,
    )
    assert tentativo.status_code in (400, 403, 404), (
        f"si può scrivere sul conto di un altro utente (risposta {tentativo.status_code})"
    )
