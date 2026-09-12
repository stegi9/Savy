"""
Endpoint per la configurazione dell'intelligenza artificiale.

Serve all'app per sapere quali fornitori esistono e per collaudare la chiave
che l'utente ha appena incollato, prima che la salvi sul proprio dispositivo.
Nessuna chiave viene conservata: quella inviata qui vive per la durata della
richiesta e serve solo a provare che funziona.
"""
from typing import List, Optional

import structlog
from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

from api.dependencies.auth import get_current_user
from models.user import User
from services.ai.client import AiError, list_models, verify
from services.ai.credentials import AiNotConfigured, build_credentials
from services.ai.providers import DEFAULT_PROVIDER, PROVIDERS

logger = structlog.get_logger()

router = APIRouter(prefix="/ai", tags=["Intelligenza artificiale"])


class ProviderInfo(BaseModel):
    """Descrizione di un fornitore, per la schermata impostazioni."""

    id: str
    label: str
    default_model: str
    suggested_models: List[str]
    api_key_url: str
    note: str
    requires_key: bool
    allows_custom_base_url: bool


class ProvidersResponse(BaseModel):
    providers: List[ProviderInfo]
    default_provider: str


class ValidateRequest(BaseModel):
    """
    Richiesta di collaudo.

    La chiave viaggia nel corpo e non nell'URL di proposito: i parametri di
    query finiscono nei log dei server e dei proxy intermedi.
    """

    provider: str = Field(..., description="Identificativo del fornitore")
    api_key: Optional[str] = Field(default=None, description="Chiave da collaudare")
    model: Optional[str] = Field(default=None, description="Modello da usare")
    base_url: Optional[str] = Field(
        default=None, description="Indirizzo alternativo, per Ollama o servizi compatibili"
    )


class ValidateResponse(BaseModel):
    valid: bool
    message: str
    model: Optional[str] = None
    available_models: List[str] = []
    retryable: bool = False


@router.get("/providers", response_model=ProvidersResponse)
async def list_providers() -> ProvidersResponse:
    """
    Elenca i fornitori supportati.

    Non richiede autenticazione: è un catalogo pubblico, e l'app lo mostra
    anche prima che l'utente abbia una chiave.
    """
    return ProvidersResponse(
        providers=[
            ProviderInfo(
                id=p.id,
                label=p.label,
                default_model=p.default_model,
                suggested_models=p.suggested_models,
                api_key_url=p.api_key_url,
                note=p.note,
                requires_key=p.requires_key,
                # Solo i servizi in dialetto OpenAI possono essere ospitati
                # altrove: per Gemini e Anthropic l'indirizzo è fisso.
                allows_custom_base_url=p.dialect == "openai",
            )
            for p in PROVIDERS.values()
        ],
        default_provider=DEFAULT_PROVIDER,
    )


@router.post("/validate", response_model=ValidateResponse)
async def validate_key(
    request: ValidateRequest,
    current_user: User = Depends(get_current_user),
) -> ValidateResponse:
    """
    Verifica che la chiave funzioni e restituisce i modelli disponibili.

    Il collaudo non si limita a leggere l'elenco dei modelli: fa una vera
    richiesta di generazione, perché esistono chiavi che possono leggere
    l'elenco ma non hanno credito per generare, e l'utente scoprirebbe il
    problema solo alla prima domanda al coach.
    """
    try:
        creds = build_credentials(
            request.provider, request.api_key, request.model, request.base_url
        )
    except AiNotConfigured as exc:
        return ValidateResponse(valid=False, message=str(exc))
    except ValueError as exc:
        return ValidateResponse(valid=False, message=str(exc))

    # Si registra chi ha collaudato cosa, mai la chiave.
    logger.info(
        "ai_key_validation",
        user_id=current_user.id,
        provider=creds.provider.id,
        model=creds.model,
    )

    try:
        await verify(creds)
    except AiError as exc:
        return ValidateResponse(
            valid=False, message=exc.message, retryable=exc.retryable
        )

    try:
        models = await list_models(creds)
    except AiError:
        # Il collaudo è già riuscito: se l'elenco non arriva si ripiega sui
        # suggerimenti, senza far fallire l'operazione.
        models = creds.provider.suggested_models

    return ValidateResponse(
        valid=True,
        message=f"Connessione a {creds.provider.label} riuscita.",
        model=creds.model,
        available_models=models,
    )
