"""
Test del livello AI con chiave dell'utente.

Il test più importante di questo file è quello sulla non persistenza: la
promessa fatta all'utente è che la sua chiave non venga mai salvata, e una
promessa del genere va verificata automaticamente, non ricordata a memoria.
"""
import pytest

from services.ai.credentials import (
    AiNotConfigured,
    build_credentials,
)
from services.ai.providers import PROVIDERS, get_provider
from utils.logging_config import scrub_secrets

# Chiavi finte, costruite per somigliare a quelle vere abbastanza da far
# scattare i filtri. Non appartengono a nessun account.
FAKE_KEYS = {
    "gemini": "AIzaSyDUMMY0000000000000000000000000000",
    "openai": "sk-proj-DUMMY000000000000000000000000000000",
    "anthropic": "sk-ant-api03-DUMMY0000000000000000000000",
    "openrouter": "sk-or-v1-DUMMY00000000000000000000000000",
    "groq": "gsk_DUMMY0000000000000000000000000000000",
}


class TestCatalogoFornitori:
    def test_ogni_fornitore_è_completo(self):
        for provider_id, provider in PROVIDERS.items():
            assert provider.id == provider_id
            assert provider.label
            assert provider.dialect in {"openai", "gemini", "anthropic"}
            assert provider.base_url.startswith("http")
            assert provider.default_model
            # Il modello predefinito deve comparire fra quelli suggeriti,
            # altrimenti l'app mostrerebbe una scelta iniziale assente
            # dall'elenco a discesa.
            assert provider.default_model in provider.suggested_models

    def test_i_fornitori_a_pagamento_indicano_dove_ottenere_la_chiave(self):
        for provider in PROVIDERS.values():
            if provider.requires_key:
                assert provider.api_key_url.startswith("https://"), provider.id

    def test_un_fornitore_sconosciuto_viene_rifiutato(self):
        with pytest.raises(ValueError) as exc:
            get_provider("fornitore-inventato")
        # Il messaggio deve elencare le alternative: è quello che l'utente,
        # o chi sviluppa, legge per capire cosa scrivere.
        assert "gemini" in str(exc.value)


class TestCostruzioneCredenziali:
    def test_senza_chiave_solleva_non_configurato(self):
        with pytest.raises(AiNotConfigured):
            build_credentials("gemini", None, None)

    def test_ollama_non_richiede_chiave(self):
        creds = build_credentials("ollama", None, None)
        assert creds.api_key is None
        assert creds.model == PROVIDERS["ollama"].default_model

    def test_il_modello_ha_un_valore_predefinito(self):
        creds = build_credentials("gemini", FAKE_KEYS["gemini"], None)
        assert creds.model == PROVIDERS["gemini"].default_model

    def test_indirizzo_personalizzato_senza_barra_finale(self):
        creds = build_credentials(
            "ollama", None, None, base_url="http://192.168.1.10:11434/v1/"
        )
        assert creds.base_url == "http://192.168.1.10:11434/v1"


class TestLaChiaveNonTrapela:
    """
    La chiave dell'utente non deve comparire in nessuna rappresentazione
    testuale dell'oggetto che la contiene: quelle finiscono nei messaggi di
    errore, nelle tracce di eccezione e nei log.
    """

    def test_repr_e_str_non_mostrano_la_chiave(self):
        key = FAKE_KEYS["openai"]
        creds = build_credentials("openai", key, "gpt-4o-mini")
        assert key not in repr(creds)
        assert key not in str(creds)
        assert key not in f"{creds}"
        assert "nascosta" in repr(creds)

    def test_la_chiave_resta_utilizzabile(self):
        # Nascondere la chiave nella rappresentazione non deve impedire di
        # usarla: sarebbe un modo silenzioso di rompere tutto.
        key = FAKE_KEYS["gemini"]
        creds = build_credentials("gemini", key, None)
        assert creds.api_key == key

    @pytest.mark.parametrize("provider_id,key", list(FAKE_KEYS.items()))
    def test_il_filtro_dei_log_riconosce_le_chiavi_nel_testo(self, provider_id, key):
        # Anche quando la chiave finisce dentro un messaggio libero, per
        # esempio il testo di un'eccezione di una libreria.
        event = {"event": "errore", "detail": f"richiesta fallita con {key}"}
        pulito = scrub_secrets(None, "info", event)
        assert key not in pulito["detail"], provider_id
        assert "<nascosto>" in pulito["detail"]

    def test_il_filtro_dei_log_oscura_i_campi_sensibili(self):
        event = {
            "event": "test",
            "api_key": FAKE_KEYS["openai"],
            "password": "segretissima",
            "authorization": "Bearer abcdefghijklmnopqrstuvwxyz123456",
            "provider": "openai",
        }
        pulito = scrub_secrets(None, "info", event)
        assert pulito["api_key"] == "<nascosto>"
        assert pulito["password"] == "<nascosto>"
        assert pulito["authorization"] == "<nascosto>"
        # I campi innocui devono sopravvivere, altrimenti i log diventano
        # inutili per capire cosa è successo.
        assert pulito["provider"] == "openai"

    def test_il_filtro_scende_dentro_strutture_annidate(self):
        key = FAKE_KEYS["anthropic"]
        event = {"event": "test", "payload": {"headers": {"x-ai-key": key}}}
        pulito = scrub_secrets(None, "info", event)
        assert pulito["payload"]["headers"]["x-ai-key"] == "<nascosto>"


class TestNessunaPersistenza:
    """
    Verifica strutturale della promessa fatta all'utente: nel codice che
    gestisce le credenziali non deve esistere alcuna scrittura su database.
    """

    def test_il_modulo_credenziali_non_tocca_il_database(self):
        import inspect

        from services.ai import credentials as modulo

        sorgente = inspect.getsource(modulo)
        for vietato in ("Session", "db.commit", "SessionLocal", "Column", "insert("):
            assert vietato not in sorgente, (
                f"il modulo delle credenziali contiene '{vietato}': "
                f"la chiave dell'utente non deve essere salvata"
            )

    def test_nessun_modello_ha_un_campo_per_la_chiave(self):
        import models

        for nome in models.__all__:
            modello = getattr(models, nome)
            colonne = {c.name.lower() for c in modello.__table__.columns}
            sospette = {c for c in colonne if "api_key" in c or "ai_key" in c}
            assert not sospette, (
                f"il modello {nome} ha le colonne {sospette}: le chiavi AI "
                f"restano sul dispositivo dell'utente e non vanno salvate"
            )


class TestEndpointFornitori:
    def test_il_catalogo_è_pubblico(self, test_client):
        # Senza autenticazione: l'app lo mostra anche a chi non ha ancora
        # una chiave, durante la configurazione iniziale.
        response = test_client.get("/api/v1/ai/providers")
        assert response.status_code == 200

        body = response.json()
        assert body["default_provider"] in {p["id"] for p in body["providers"]}
        assert len(body["providers"]) == len(PROVIDERS)

    def test_il_catalogo_non_contiene_chiavi(self, test_client):
        testo = test_client.get("/api/v1/ai/providers").text
        for key in FAKE_KEYS.values():
            assert key not in testo
        assert "AIza" not in testo
        assert "sk-" not in testo

    def test_il_collaudo_richiede_autenticazione(self, test_client):
        response = test_client.post(
            "/api/v1/ai/validate", json={"provider": "gemini", "api_key": "x"}
        )
        assert response.status_code == 401

    def test_un_fornitore_sconosciuto_non_fa_fallire_la_richiesta(
        self, test_client, auth_headers
    ):
        # Deve rispondere 200 con valid=false, non un errore: l'app mostra
        # il messaggio all'utente invece di una schermata rotta.
        response = test_client.post(
            "/api/v1/ai/validate",
            json={"provider": "inesistente", "api_key": "x"},
            headers=auth_headers,
        )
        assert response.status_code == 200
        body = response.json()
        assert body["valid"] is False
        assert "non riconosciuto" in body["message"].lower()

    def test_chiave_mancante_produce_un_messaggio_utile(
        self, test_client, auth_headers
    ):
        response = test_client.post(
            "/api/v1/ai/validate",
            json={"provider": "gemini"},
            headers=auth_headers,
        )
        assert response.status_code == 200
        body = response.json()
        assert body["valid"] is False
        # Il messaggio deve dire dove andare, non solo che manca qualcosa.
        assert "impostazioni" in body["message"].lower()
