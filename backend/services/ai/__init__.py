"""
Intelligenza artificiale con la chiave dell'utente.

Il server non possiede chiavi: ogni richiesta porta con sé quella di chi la
fa, e nulla viene conservato.
"""
from services.ai.client import AiError, chat, chat_json, list_models, verify
from services.ai.credentials import (
    AiCredentials,
    AiNotConfigured,
    ai_credentials,
    build_credentials,
)
from services.ai.providers import PROVIDERS, Provider, get_provider

__all__ = [
    "AiCredentials",
    "AiError",
    "AiNotConfigured",
    "PROVIDERS",
    "Provider",
    "ai_credentials",
    "build_credentials",
    "chat",
    "chat_json",
    "get_provider",
    "list_models",
    "verify",
]
