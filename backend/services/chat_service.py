"""
Il coach finanziario, visto dal controller della chat.
"""
from typing import Dict, List, Optional

import structlog
from sqlalchemy.orm import Session

from services.coach import rispondi

logger = structlog.get_logger()


class ChatService:
    """Risponde ai messaggi della chat con il coach."""

    def __init__(self, db: Session):
        self.db = db

    async def process_chat_message(
        self,
        user_id: str,
        message: str,
        ai_credentials=None,
        history: Optional[List[Dict[str, str]]] = None,
    ) -> dict:
        logger.info("processing_chat_message", user_id=user_id)
        return await rispondi(
            self.db,
            user_id,
            message,
            cronologia=history,
            credentials=ai_credentials,
        )
