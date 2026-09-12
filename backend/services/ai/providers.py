"""
Catalogo dei fornitori di intelligenza artificiale supportati.

Ogni utente porta la propria chiave: qui c'è solo la descrizione di come si
parla con ciascun servizio, mai una credenziale.

La maggior parte dei fornitori espone la stessa interfaccia di OpenAI, quindi
cambia soltanto l'indirizzo di base. Fanno eccezione Google e Anthropic, che
hanno un formato proprio: da qui i tre soli dialetti in `client.py`.
"""
from dataclasses import dataclass, field
from typing import Dict, List, Optional


@dataclass(frozen=True)
class Provider:
    """Come raggiungere un fornitore e cosa dire all'utente che lo sceglie."""

    id: str
    label: str
    dialect: str  # "openai" | "gemini" | "anthropic"
    base_url: str
    default_model: str
    suggested_models: List[str] = field(default_factory=list)
    # Dove l'utente ottiene la chiave: finisce nella schermata impostazioni.
    api_key_url: str = ""
    # Nota mostrata sotto il nome, per orientare la scelta.
    note: str = ""
    requires_key: bool = True
    # Prefisso atteso della chiave, usato per accorgersi di un incollaggio
    # sbagliato prima di sprecare una chiamata di rete.
    key_prefix: Optional[str] = None


PROVIDERS: Dict[str, Provider] = {
    "gemini": Provider(
        id="gemini",
        label="Google Gemini",
        dialect="gemini",
        base_url="https://generativelanguage.googleapis.com/v1beta",
        default_model="gemini-2.0-flash",
        suggested_models=["gemini-2.0-flash", "gemini-2.5-flash", "gemini-2.5-pro"],
        api_key_url="https://aistudio.google.com/apikey",
        note="Ha un piano gratuito generoso: è la scelta più semplice per iniziare.",
        key_prefix="AIza",
    ),
    "openai": Provider(
        id="openai",
        label="OpenAI",
        dialect="openai",
        base_url="https://api.openai.com/v1",
        default_model="gpt-4o-mini",
        suggested_models=["gpt-4o-mini", "gpt-4o"],
        api_key_url="https://platform.openai.com/api-keys",
        note="A consumo, senza piano gratuito. Richiede credito prepagato.",
        key_prefix="sk-",
    ),
    "anthropic": Provider(
        id="anthropic",
        label="Anthropic Claude",
        dialect="anthropic",
        base_url="https://api.anthropic.com/v1",
        default_model="claude-haiku-4-5-20251001",
        suggested_models=["claude-haiku-4-5-20251001", "claude-sonnet-5"],
        api_key_url="https://console.anthropic.com/settings/keys",
        note="A consumo. Haiku è il modello economico, adatto a questo uso.",
        key_prefix="sk-ant-",
    ),
    "openrouter": Provider(
        id="openrouter",
        label="OpenRouter",
        dialect="openai",
        base_url="https://openrouter.ai/api/v1",
        default_model="google/gemini-2.0-flash-exp:free",
        suggested_models=[
            "google/gemini-2.0-flash-exp:free",
            "meta-llama/llama-3.3-70b-instruct",
        ],
        api_key_url="https://openrouter.ai/keys",
        note="Un'unica chiave per decine di modelli, alcuni gratuiti.",
        key_prefix="sk-or-",
    ),
    "groq": Provider(
        id="groq",
        label="Groq",
        dialect="openai",
        base_url="https://api.groq.com/openai/v1",
        default_model="llama-3.3-70b-versatile",
        suggested_models=["llama-3.3-70b-versatile", "llama-3.1-8b-instant"],
        api_key_url="https://console.groq.com/keys",
        note="Molto veloce, con un piano gratuito soggetto a limiti di frequenza.",
        key_prefix="gsk_",
    ),
    "mistral": Provider(
        id="mistral",
        label="Mistral",
        dialect="openai",
        base_url="https://api.mistral.ai/v1",
        default_model="mistral-small-latest",
        suggested_models=["mistral-small-latest", "mistral-large-latest"],
        api_key_url="https://console.mistral.ai/api-keys",
        note="Fornitore europeo: i dati restano nell'Unione.",
    ),
    "ollama": Provider(
        id="ollama",
        label="Ollama (sul tuo computer)",
        dialect="openai",
        base_url="http://localhost:11434/v1",
        default_model="llama3.2",
        suggested_models=["llama3.2", "qwen2.5", "mistral"],
        note=(
            "Modelli in esecuzione sul tuo computer: nessun costo e nessun dato "
            "che esce di casa. Il telefono deve però poter raggiungere il PC."
        ),
        requires_key=False,
    ),
}

DEFAULT_PROVIDER = "gemini"


def get_provider(provider_id: Optional[str]) -> Provider:
    """
    Restituisce la descrizione di un fornitore.

    Solleva ValueError se l'identificativo non è noto: meglio un errore
    esplicito che una chiamata verso un indirizzo inventato.
    """
    key = (provider_id or DEFAULT_PROVIDER).strip().lower()
    if key not in PROVIDERS:
        disponibili = ", ".join(sorted(PROVIDERS))
        raise ValueError(
            f"Fornitore AI '{provider_id}' non riconosciuto. Disponibili: {disponibili}"
        )
    return PROVIDERS[key]
