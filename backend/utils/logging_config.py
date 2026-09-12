"""
Configurazione del logging strutturato.
"""
import logging
import re
from typing import Any, Dict

import structlog

from config import settings

# Nomi di campo il cui contenuto non deve mai comparire nei log, in nessuna
# forma. L'elenco è volutamente più ampio del necessario: costa nulla e
# protegge anche dai campi che qualcuno aggiungerà in futuro.
SENSITIVE_KEYS = frozenset(
    {
        "api_key",
        "apikey",
        "x-ai-key",
        "x_ai_key",
        "password",
        "hashed_password",
        "token",
        "access_token",
        "refresh_token",
        "authorization",
        "secret",
        "jwt_secret_key",
        "smtp_password",
    }
)

# Chiavi riconoscibili dalla loro forma, per intercettarle anche quando
# finiscono dentro un messaggio di testo invece che in un campo dedicato.
SECRET_PATTERNS = [
    re.compile(r"\bAIza[0-9A-Za-z_\-]{30,}"),          # Google
    re.compile(r"\bsk-ant-[0-9A-Za-z_\-]{20,}"),        # Anthropic
    re.compile(r"\bsk-or-[0-9A-Za-z_\-]{20,}"),         # OpenRouter
    re.compile(r"\bsk-[0-9A-Za-z_\-]{20,}"),            # OpenAI
    re.compile(r"\bgsk_[0-9A-Za-z_\-]{20,}"),           # Groq
    re.compile(r"\bBearer\s+[0-9A-Za-z._\-]{20,}"),     # intestazioni copiate
]

REDACTED = "<nascosto>"


def _scrub_text(value: str) -> str:
    """Sostituisce nel testo qualunque cosa somigli a una chiave API."""
    for pattern in SECRET_PATTERNS:
        value = pattern.sub(REDACTED, value)
    return value


def _scrub(value: Any) -> Any:
    """Applica la ripulitura in profondità, attraverso liste e dizionari."""
    if isinstance(value, str):
        return _scrub_text(value)
    if isinstance(value, dict):
        return {
            k: (REDACTED if k.lower() in SENSITIVE_KEYS else _scrub(v))
            for k, v in value.items()
        }
    if isinstance(value, (list, tuple)):
        return type(value)(_scrub(v) for v in value)
    return value


def scrub_secrets(_logger, _method_name, event_dict: Dict[str, Any]) -> Dict[str, Any]:
    """
    Processore structlog che rimuove i segreti prima della scrittura.

    Le chiavi AI appartengono agli utenti e non devono lasciare traccia: sono
    in memoria per la durata della richiesta e basta. Questo filtro è la rete
    di sicurezza per i punti in cui qualcuno registri per sbaglio un oggetto
    intero o il testo di un'eccezione che le contiene.
    """
    return {
        key: (REDACTED if key.lower() in SENSITIVE_KEYS else _scrub(value))
        for key, value in event_dict.items()
    }


def configure_logging():
    """Imposta il logging strutturato per l'applicazione."""
    logging.basicConfig(
        format="%(message)s",
        level=getattr(logging, settings.log_level.upper(), logging.INFO),
    )

    structlog.configure(
        processors=[
            structlog.stdlib.filter_by_level,
            structlog.stdlib.add_logger_name,
            structlog.stdlib.add_log_level,
            structlog.processors.TimeStamper(fmt="iso"),
            structlog.processors.StackInfoRenderer(),
            structlog.processors.format_exc_info,
            structlog.processors.UnicodeDecoder(),
            # Subito prima della resa: qualunque cosa sia stata aggiunta al
            # contesto da qui in su passa comunque dal filtro.
            scrub_secrets,
            structlog.processors.JSONRenderer()
            if settings.is_production
            else structlog.dev.ConsoleRenderer(),
        ],
        wrapper_class=structlog.stdlib.BoundLogger,
        context_class=dict,
        logger_factory=structlog.stdlib.LoggerFactory(),
        cache_logger_on_first_use=True,
    )
