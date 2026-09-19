"""
Chat controller (FastAPI router).
"""
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session
from db.database import get_db
from services.chat_service import ChatService
from schemas import ChatRequest, ChatResponse
from api.dependencies.auth import get_current_user
from models.user import User
from services.ai.credentials import AiCredentials, ai_credentials
from utils.exceptions import LLMServiceException, DatabaseException, ValidationException
from utils.validators import validate_user_query
import structlog

logger = structlog.get_logger()

router = APIRouter(prefix="/chat", tags=["Chat"])


@router.post("", response_model=ChatResponse)
async def chat_endpoint(
    request: ChatRequest,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
    credentials: AiCredentials | None = Depends(ai_credentials),
):
    """
    Il coach finanziario.

    Risponde a domande sulle finanze dell'utente leggendo i suoi dati: se una
    spesa è sostenibile, dove vanno i soldi, come va un mese rispetto agli
    altri. La cronologia arriva dall'app, che è l'unica a conservarla.
    """
    logger.info(
        "chat_request_received",
        user_id=current_user.id,
        message=request.message[:100]  # Truncate for privacy
    )
    
    # Validate user query
    is_valid, error_msg = validate_user_query(request.message)
    if not is_valid:
        raise ValidationException("message", error_msg)
    
    try:
        service = ChatService(db)
        result = await service.process_chat_message(
            current_user.id,
            request.message,
            credentials,
            history=[m.model_dump() for m in request.history],
        )
        
        logger.info(
            "chat_request_completed",
            user_id=current_user.id,
            decision=result.get("decision")
        )
        
        return ChatResponse(
            decision=result["decision"],
            reasoning=result["reasoning"],
            suggestion=result.get("suggestion"),
            ai_source=result.get("ai_source", "rules"),
        )
        
    except LLMServiceException as e:
        logger.error("chat_llm_error", user_id=current_user.id, error=str(e))
        raise
    
    except DatabaseException as e:
        logger.error("chat_db_error", user_id=current_user.id, error=str(e))
        raise
    
    except Exception as e:
        logger.error(
            "chat_request_failed",
            user_id=current_user.id,
            error=str(e),
            exc_type=type(e).__name__
        )
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail="Errore nell'elaborazione del messaggio. Riprova più tardi."
        )




