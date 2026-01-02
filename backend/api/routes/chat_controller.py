"""
Chat controller (FastAPI router).
"""
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session
from db.database import get_db
from services.chat_service import ChatService
from schemas import ChatRequest, ChatResponse
import structlog

logger = structlog.get_logger()

router = APIRouter(prefix="/chat", tags=["Chat"])

# Demo user UUID
DEMO_USER_UUID = "00000000-0000-0000-0000-000000000001"


@router.post("", response_model=ChatResponse)
async def chat_endpoint(request: ChatRequest, db: Session = Depends(get_db)):
    """
    Chat endpoint for "Cocktail Check" AI coach.
    
    User asks a natural language question about spending sustainability.
    The AI agent analyzes the user's financial situation and provides advice.
    """
    user_id = DEMO_USER_UUID  # TODO: Get from JWT token
    
    logger.info(
        "chat_request_received",
        user_id=user_id,
        message=request.message
    )
    
    try:
        service = ChatService(db)
        result = await service.process_chat_message(user_id, request.message)
        
        return ChatResponse(
            decision=result["decision"],
            reasoning=result["reasoning"]
        )
        
    except Exception as e:
        logger.error("chat_request_failed", error=str(e))
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Errore nell'elaborazione del messaggio: {str(e)}"
        )


