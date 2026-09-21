"""
Un modulo non valido deve dire perché, in una frase.

Il caso da cui nasce: un utente si registrava con «ciao1234», il server
rispondeva 422 con il motivo giusto sepolto in una lista, e l'app — che
mostra `detail` solo quando è una frase — diceva «Registrazione non
riuscita. Riprova.». Riprovare non serviva a niente.
"""
from utils.errori_validazione import frase
from utils.validators import validate_password_strength


def _registra(test_client, password, **altro):
    corpo = {
        "email": "nuovo@example.com",
        "password": password,
        "full_name": "Mario Rossi",
        **altro,
    }
    return test_client.post("/api/v1/auth/register", json=corpo)


def test_la_password_senza_maiuscola_dice_cosa_manca(test_client):
    r = _registra(test_client, "ciao1234")
    assert r.status_code == 422
    assert r.json()["detail"] == (
        "La password deve contenere almeno una lettera maiuscola."
    )


def test_la_password_corta_lo_dice_in_italiano(test_client):
    """Il limite di lunghezza lo applica Pydantic, in inglese: va tradotto."""
    r = _registra(test_client, "Ab1!")
    assert r.status_code == 422
    assert r.json()["detail"] == "La password deve avere almeno 8 caratteri."


def test_la_password_non_torna_indietro_nella_risposta(test_client):
    """
    La forma predefinita di FastAPI rimanda il valore sbagliato: per una
    password vuol dire rispedirla in chiaro in ogni risposta d'errore, che
    finisce nei log di chiunque stia in mezzo.
    """
    r = _registra(test_client, "segretissima")
    assert "segretissima" not in r.text
    assert r.json()["errors"], "la lista resta, per chi fa il debug"


def test_un_campo_mancante_si_accorda_col_nome(test_client):
    r = test_client.post(
        "/api/v1/auth/register",
        json={"password": "Password1!", "full_name": "Mario"},
    )
    assert r.status_code == 422
    assert r.json()["detail"] == "L'email è obbligatoria."


def test_un_simbolo_qualunque_vale(test_client):
    """«€» o «'» sono simboli: prima venivano rifiutati."""
    for password in ("Password1€", "Password1'", "Password1~"):
        assert validate_password_strength(password) == (True, None), password
    # Uno spazio invece non basta.
    ok, messaggio = validate_password_strength("Password 1")
    assert not ok and "simbolo" in messaggio


def test_una_password_valida_registra(test_client):
    assert _registra(test_client, "Password1€").status_code == 201


def test_la_frase_di_un_campo_sconosciuto():
    assert (
        frase([{"type": "string_too_long", "loc": ["body", "note"], "ctx": {"max_length": 5}}])
        == "Il campo «note» può avere al massimo 5 caratteri."
    )
    assert frase([]) == "Alcuni dati non sono validi. Controlla e riprova."
