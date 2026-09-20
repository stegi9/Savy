"""
La nascita di un utente.

Un profilo da solo non basta: senza categorie ogni spesa resterebbe da
categorizzare, e senza un conto la prima spesa non avrebbe dove andare.
Le tre cose vanno fatte insieme, e stanno qui perché ora i modi di
registrarsi sono due — email e password, oppure Google — e l'invariante
deve valere per entrambi.
"""
from typing import Optional

import structlog
from sqlalchemy.orm import Session

from models.user import User
from repositories.category_repository import CategoryRepository
from repositories.user_repository import UserRepository
from services.account_service import AccountService

logger = structlog.get_logger()

CURRENCY = "EUR"


def nuovo_utente(
    db: Session,
    *,
    email: str,
    full_name: str,
    hashed_password: Optional[str] = None,
    google_sub: Optional[str] = None,
    email_verified: bool = False,
    email_verification_token: Optional[str] = None,
    email_verification_expires=None,
) -> User:
    """Crea il profilo con le sue categorie e il suo primo conto."""
    user = UserRepository(db).create(
        {
            "email": email,
            "hashed_password": hashed_password,
            "google_sub": google_sub,
            "full_name": full_name,
            "current_balance": 0.00,
            "monthly_budget": 2000.00,
            "currency": CURRENCY,
            "email_verified": email_verified,
            "email_verification_token": email_verification_token,
            "email_verification_expires": email_verification_expires,
        }
    )

    CategoryRepository(db).initialize_system_categories(user.id)
    AccountService(db).ensure_default(user.id, currency=user.currency or CURRENCY)

    logger.info(
        "utente_creato",
        user_id=user.id,
        con_google=google_sub is not None,
    )
    return user
