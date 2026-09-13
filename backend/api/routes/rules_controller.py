"""
Regole di categorizzazione personali.

«Se l'esercente contiene ESSELUNGA, categoria Spesa.» Le regole vengono
applicate prima dell'AI, quindi rendono la classificazione prevedibile e
gratuita per i negozi che si frequentano davvero. Ne nasce una anche ogni
volta che l'utente corregge la categoria di un movimento.
"""
from typing import List, Optional

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field, field_validator
from sqlalchemy.orm import Session
import structlog

from api.dependencies.auth import get_current_user
from db.database import get_db
from models.user import User
from repositories.category_repository import CategoryRepository
from repositories.merchant_rule_repository import MerchantRuleRepository

logger = structlog.get_logger()

router = APIRouter(prefix="/rules", tags=["rules"])


class RuleCreate(BaseModel):
    merchant_pattern: str = Field(..., min_length=2, max_length=255)
    category_id: str

    @field_validator("merchant_pattern")
    @classmethod
    def normalizza(cls, v: str) -> str:
        # Stessa forma con cui il repository confronta: minuscolo, senza
        # spazi ai lati.
        v = v.strip().lower()
        if len(v) < 2:
            raise ValueError("Il testo da riconoscere deve avere almeno 2 caratteri")
        return v


class RuleResponse(BaseModel):
    id: str
    merchant_pattern: str
    category_id: str
    category_name: Optional[str] = None
    category_color: Optional[str] = None
    category_icon: Optional[str] = None


def _serializza(rule, categorie_per_id) -> RuleResponse:
    cat = categorie_per_id.get(rule.category_id)
    return RuleResponse(
        id=rule.id,
        merchant_pattern=rule.merchant_pattern,
        category_id=rule.category_id,
        category_name=cat.name if cat else None,
        category_color=cat.color if cat else None,
        category_icon=cat.icon if cat else None,
    )


@router.get("", response_model=List[RuleResponse])
async def list_rules(
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Tutte le regole dell'utente, con nome e colore della categoria."""
    categorie = {c.id: c for c in CategoryRepository(db).get_user_categories(current_user.id)}
    regole = MerchantRuleRepository(db).get_user_rules(current_user.id)
    return [_serializza(r, categorie) for r in regole]


@router.post("", response_model=RuleResponse, status_code=status.HTTP_201_CREATED)
async def create_rule(
    request: RuleCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """Crea una regola, o aggiorna la categoria se quel testo esiste già."""
    categoria = CategoryRepository(db).get_by_id_and_user(request.category_id, current_user.id)
    if not categoria:
        raise HTTPException(status_code=404, detail="Categoria non trovata")

    regola = MerchantRuleRepository(db).save_rule(
        user_id=current_user.id,
        merchant=request.merchant_pattern,
        category_id=request.category_id,
    )
    logger.info("rule_saved", user_id=current_user.id, pattern=request.merchant_pattern)
    return _serializza(regola, {categoria.id: categoria})


@router.delete("/{rule_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_rule(
    rule_id: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    repo = MerchantRuleRepository(db)
    regola = repo.get_user_rule(current_user.id, rule_id)
    if not regola:
        raise HTTPException(status_code=404, detail="Regola non trovata")
    repo.delete(regola.id)
    logger.info("rule_deleted", user_id=current_user.id, rule_id=rule_id)
