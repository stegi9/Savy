"""
Authentication dependencies for FastAPI.
"""
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPBearer, HTTPAuthorizationCredentials
from sqlalchemy.orm import Session
from typing import Optional

from db.database import get_db
from repositories.user_repository import UserRepository
from utils.security import TokenError, decode_access_token_verbose
from models.user import User

# HTTP Bearer token scheme (auto_error=False to handle 401 manually)
security = HTTPBearer(auto_error=False)


import structlog

logger = structlog.get_logger()

async def get_current_user(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(security),
    db: Session = Depends(get_db)
) -> User:
    """
    Dependency to get the current authenticated user from JWT token.
    """
    if not credentials:
        logger.warning("auth_failed_no_credentials")
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="Not authenticated",
            headers={"WWW-Authenticate": "Bearer"},
        )

    token = credentials.credentials
    
    try:
        user_id = decode_access_token_verbose(token)
    except TokenError as errore:
        # Si registra il motivo, non il token: dieci caratteri di JWT non
        # dicono nulla a chi legge i log, e il token intero è una credenziale.
        logger.warning(
            "auth_failed",
            reason=errore.reason,
            explanation=errore.message,
        )
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail=(
                "Sessione scaduta"
                if errore.reason == "expired"
                else "Credenziali non valide"
            ),
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    # Get user from database
    user_repo = UserRepository(db)
    user = user_repo.get_by_id(user_id)
    
    if user is None:
        logger.warning("auth_failed_user_not_found", user_id=user_id)
        raise HTTPException(
            status_code=status.HTTP_401_UNAUTHORIZED,
            detail="User not found",
            headers={"WWW-Authenticate": "Bearer"},
        )
    
    return user


async def get_current_user_optional(
    credentials: Optional[HTTPAuthorizationCredentials] = Depends(security),
    db: Session = Depends(get_db)
) -> Optional[User]:
    """
    Optional dependency to get current user (allows anonymous access).
    
    Returns None if no valid token is provided.
    """
    if credentials is None:
        return None
    
    try:
        return await get_current_user(credentials, db)
    except HTTPException:
        return None

