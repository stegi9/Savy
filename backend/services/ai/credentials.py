"""
Credenziali AI dell'utente, valide per una sola richiesta.

Regola di questo modulo: la chiave arriva in un'intestazione HTTP, vive nella
memoria del processo per la durata della richiesta e non viene mai scritta —
non nel database, non su disco, non nei log. Chi legge questo file dovrebbe
poterlo verificare a colpo d'occhio, e ogni modifica che introduca una
scrittura va considerata un errore.
"""
from dataclasses import dataclass
from typing import Optional

from fastapi import Header

from services.ai.providers import Provider, get_provider

# Nomi delle intestazioni, dichiarati qui una volta sola perché il frontend e
# il filtro dei log facciano riferimento alla stessa fonte.
HEADER_PROVIDER = "X-AI-Provider"
HEADER_KEY = "X-AI-Key"
HEADER_MODEL = "X-AI-Model"
HEADER_BASE_URL = "X-AI-Base-Url"


@dataclass(frozen=True)
class AiCredentials:
    """Cosa serve per fare una chiamata AI a nome dell'utente."""

    provider: Provider
    api_key: Optional[str]
    model: str
    base_url: str

    def __repr__(self) -> str:
        # Ridefinito di proposito: l'oggetto finisce dentro tracce di
        # eccezioni e messaggi di debug, e la rappresentazione predefinita
        # di una dataclass stamperebbe la chiave in chiaro.
        return (
            f"AiCredentials(provider={self.provider.id!r}, "
            f"model={self.model!r}, api_key=<nascosta>)"
        )

    __str__ = __repr__


class AiNotConfigured(Exception):
    """
    L'utente non ha ancora inserito una chiave.

    Non è un errore da segnalare come guasto: l'app funziona senza AI, e
    chi chiama deve poter ripiegare sul comportamento senza intelligenza
    artificiale invece di mostrare una schermata di errore.
    """


def build_credentials(
    provider_id: Optional[str],
    api_key: Optional[str],
    model: Optional[str],
    base_url: Optional[str] = None,
) -> AiCredentials:
    """
    Costruisce le credenziali validando quel che si può senza usare la rete.

    Solleva AiNotConfigured se manca la chiave per un fornitore che la
    richiede, così il chiamante distingue "non configurato" da "configurato
    male" senza dover interpretare un messaggio di errore.
    """
    provider = get_provider(provider_id)

    key = (api_key or "").strip() or None
    if provider.requires_key and not key:
        raise AiNotConfigured(
            f"Per usare {provider.label} serve una chiave API. "
            f"Puoi inserirla in Impostazioni → Intelligenza artificiale."
        )

    return AiCredentials(
        provider=provider,
        api_key=key,
        model=(model or "").strip() or provider.default_model,
        # L'indirizzo personalizzato serve a Ollama e ai servizi compatibili
        # ospitati altrove; per tutti gli altri resta quello del catalogo.
        base_url=(base_url or "").strip().rstrip("/") or provider.base_url,
    )


async def ai_credentials(
    x_ai_provider: Optional[str] = Header(default=None, alias=HEADER_PROVIDER),
    x_ai_key: Optional[str] = Header(default=None, alias=HEADER_KEY),
    x_ai_model: Optional[str] = Header(default=None, alias=HEADER_MODEL),
    x_ai_base_url: Optional[str] = Header(default=None, alias=HEADER_BASE_URL),
) -> Optional[AiCredentials]:
    """
    Dipendenza FastAPI: legge le credenziali dalle intestazioni.

    Restituisce None quando l'utente non ha configurato l'AI, invece di
    rifiutare la richiesta: le funzioni che la usano hanno tutte un
    comportamento alternativo.
    """
    if not x_ai_provider and not x_ai_key:
        return None
    try:
        return build_credentials(x_ai_provider, x_ai_key, x_ai_model, x_ai_base_url)
    except AiNotConfigured:
        return None
