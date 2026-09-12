"""
Classificazione dei token rifiutati.

Un token può essere respinto per motivi che richiedono reazioni opposte: uno
scaduto va rinnovato in silenzio, uno con firma sbagliata significa che il
segreto del server è cambiato e l'utente deve rientrare. Finché entrambi
finivano nei log come "invalid token" non c'era modo di sapere, guardando un
servizio in produzione, quale delle due cose stesse accadendo.
"""
import jwt as pyjwt
import pytest

from config import settings
from utils.security import (
    TokenError,
    create_access_token,
    decode_access_token,
    decode_access_token_verbose,
)


def _token(payload: dict, secret: str | None = None) -> str:
    return pyjwt.encode(
        payload,
        secret or settings.jwt_secret_key,
        algorithm=settings.jwt_algorithm,
    )


def test_un_token_valido_restituisce_l_utente():
    token = create_access_token({"sub": "utente-abc"})
    assert decode_access_token_verbose(token) == "utente-abc"
    assert decode_access_token(token) == "utente-abc"


class TestMotiviDelRifiuto:
    def test_scaduto(self):
        vecchio = _token({"sub": "u", "type": "access", "exp": 1_000_000_000})
        with pytest.raises(TokenError) as exc:
            decode_access_token_verbose(vecchio)
        assert exc.value.reason == "expired"

    def test_firma_di_un_altro_segreto(self):
        """
        È il caso che si verifica ricreando il servizio di hosting: la chiave
        di firma cambia e tutti i token già emessi smettono di valere.
        """
        estraneo = _token(
            {"sub": "u", "type": "access", "exp": 9_999_999_999},
            secret="un-segreto-completamente-diverso",
        )
        with pytest.raises(TokenError) as exc:
            decode_access_token_verbose(estraneo)
        assert exc.value.reason == "bad_signature"
        # Il messaggio deve spiegare la causa a chi legge i log, non
        # limitarsi a dire che il token non va bene.
        assert "JWT_SECRET_KEY" in exc.value.message

    def test_malformato(self):
        with pytest.raises(TokenError) as exc:
            decode_access_token_verbose("questo-non-e-un-token")
        assert exc.value.reason == "malformed"

    def test_un_refresh_token_non_vale_come_accesso(self):
        refresh = _token({"sub": "u", "type": "refresh", "exp": 9_999_999_999})
        with pytest.raises(TokenError) as exc:
            decode_access_token_verbose(refresh)
        assert exc.value.reason == "wrong_type"

    def test_senza_utente(self):
        anonimo = _token({"type": "access", "exp": 9_999_999_999})
        with pytest.raises(TokenError) as exc:
            decode_access_token_verbose(anonimo)
        assert exc.value.reason == "no_subject"


class TestRispostaAlClient:
    def test_un_token_scaduto_dice_che_la_sessione_e_scaduta(self, test_client):
        scaduto = _token({"sub": "u", "type": "access", "exp": 1_000_000_000})
        risposta = test_client.get(
            "/api/v1/auth/me", headers={"Authorization": f"Bearer {scaduto}"}
        )
        assert risposta.status_code == 401
        assert "scaduta" in risposta.json()["detail"].lower()

    def test_un_token_contraffatto_non_rivela_il_motivo(self, test_client):
        """
        All'utente si dice solo che le credenziali non vanno: il motivo
        preciso resta nei log del server, dove serve a chi mantiene il
        servizio e non a chi sta provando a indovinare un token.
        """
        falso = _token(
            {"sub": "u", "type": "access", "exp": 9_999_999_999},
            secret="segreto-di-un-attaccante",
        )
        risposta = test_client.get(
            "/api/v1/auth/me", headers={"Authorization": f"Bearer {falso}"}
        )
        assert risposta.status_code == 401
        dettaglio = risposta.json()["detail"].lower()
        assert "firma" not in dettaglio
        assert "jwt_secret" not in dettaglio

    def test_il_token_non_finisce_nei_log(self):
        """
        Prima si registrava l'inizio del token: dieci caratteri di JWT non
        dicono nulla di utile e sono comunque parte di una credenziale.
        """
        import inspect

        from api.dependencies import auth

        sorgente = inspect.getsource(auth)
        assert "token_preview" not in sorgente
        assert "token[:10]" not in sorgente
