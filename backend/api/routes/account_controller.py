"""
API dei conti.
"""
from typing import List, Optional

import structlog
from fastapi import APIRouter, Depends, Query, status
from pydantic import BaseModel, Field, field_validator
from sqlalchemy.orm import Session

from api.dependencies.auth import get_current_user
from db.database import get_db
from models.account import ACCOUNT_TYPES
from models.user import User
from services.account_service import AccountService

logger = structlog.get_logger()

router = APIRouter(prefix="/accounts", tags=["Conti"])


class AccountCreate(BaseModel):
    name: str = Field(..., min_length=1, max_length=100)
    account_type: str = Field(default="checking")
    initial_balance: float = Field(default=0.0)
    currency: str = Field(default="EUR", min_length=3, max_length=3)
    color: Optional[str] = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")
    icon: Optional[str] = Field(default=None, max_length=50)

    @field_validator("account_type")
    @classmethod
    def tipo_valido(cls, v: str) -> str:
        if v not in ACCOUNT_TYPES:
            raise ValueError(f"Tipo non valido. Ammessi: {', '.join(ACCOUNT_TYPES)}")
        return v

    @field_validator("name")
    @classmethod
    def nome_non_vuoto(cls, v: str) -> str:
        pulito = v.strip()
        if not pulito:
            raise ValueError("Il nome del conto non può essere vuoto")
        return pulito


class AccountUpdate(BaseModel):
    name: Optional[str] = Field(default=None, min_length=1, max_length=100)
    account_type: Optional[str] = None
    initial_balance: Optional[float] = None
    color: Optional[str] = Field(default=None, pattern=r"^#[0-9A-Fa-f]{6}$")
    icon: Optional[str] = Field(default=None, max_length=50)
    position: Optional[int] = None


class AccountResponse(BaseModel):
    id: str
    name: str
    account_type: str
    initial_balance: float
    current_balance: float
    currency: str
    color: Optional[str] = None
    icon: Optional[str] = None
    position: int
    is_archived: bool
    transaction_count: int


class AccountsSummary(BaseModel):
    """Elenco dei conti più il totale, che è ciò che serve alla dashboard."""

    accounts: List[AccountResponse]
    total_balance: float
    currency: str


@router.get("", response_model=AccountsSummary)
async def list_accounts(
    include_archived: bool = Query(
        default=False, description="Include anche i conti chiusi"
    ),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Conti dell'utente con i rispettivi saldi, più il totale.

    Alla prima chiamata, se l'utente non ha ancora conti, ne viene creato uno
    predefinito: senza, non avrebbe dove registrare la prima spesa.
    """
    service = AccountService(db)
    service.ensure_default(current_user.id, currency=current_user.currency or "EUR")

    conti = service.list_with_balances(current_user.id, include_archived=include_archived)
    return AccountsSummary(
        accounts=[AccountResponse(**c) for c in conti],
        total_balance=float(service.total_balance(current_user.id)),
        currency=current_user.currency or "EUR",
    )


@router.post("", response_model=AccountResponse, status_code=status.HTTP_201_CREATED)
async def create_account(
    request: AccountCreate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    service = AccountService(db)
    account = service.create(
        user_id=current_user.id,
        name=request.name,
        account_type=request.account_type,
        initial_balance=request.initial_balance,
        currency=request.currency,
        color=request.color,
        icon=request.icon,
    )
    logger.info("account_created", user_id=current_user.id, account_id=account.id)

    saldo = service.repo.balance(account.id, current_user.id)
    return AccountResponse(
        id=account.id,
        name=account.name,
        account_type=account.account_type,
        initial_balance=float(account.initial_balance or 0),
        current_balance=float(saldo),
        currency=account.currency,
        color=account.color,
        icon=account.icon,
        position=account.position,
        is_archived=account.is_archived,
        transaction_count=0,
    )


@router.put("/{account_id}", response_model=AccountResponse)
async def update_account(
    account_id: str,
    request: AccountUpdate,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    service = AccountService(db)
    account = service.update(
        account_id, current_user.id, **request.model_dump(exclude_unset=True)
    )
    saldo = service.repo.balance(account.id, current_user.id)
    return AccountResponse(
        id=account.id,
        name=account.name,
        account_type=account.account_type,
        initial_balance=float(account.initial_balance or 0),
        current_balance=float(saldo),
        currency=account.currency,
        color=account.color,
        icon=account.icon,
        position=account.position,
        is_archived=account.is_archived,
        transaction_count=service.repo.count_transactions(account.id),
    )


@router.post("/{account_id}/archive", response_model=AccountResponse)
async def archive_account(
    account_id: str,
    archived: bool = Query(default=True),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Chiude o riapre un conto.

    Archiviare non tocca i movimenti: il conto sparisce dalle scelte e dal
    totale, ma i report sui periodi passati restano quelli di sempre.
    """
    service = AccountService(db)
    account = service.archive(account_id, current_user.id, archiviato=archived)
    saldo = service.repo.balance(account.id, current_user.id)
    return AccountResponse(
        id=account.id,
        name=account.name,
        account_type=account.account_type,
        initial_balance=float(account.initial_balance or 0),
        current_balance=float(saldo),
        currency=account.currency,
        color=account.color,
        icon=account.icon,
        position=account.position,
        is_archived=account.is_archived,
        transaction_count=service.repo.count_transactions(account.id),
    )


@router.delete("/{account_id}", status_code=status.HTTP_204_NO_CONTENT)
async def delete_account(
    account_id: str,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user),
):
    """
    Elimina un conto senza movimenti.

    Con dei movimenti risponde 409 e invita ad archiviare: cancellarlo
    lascerebbe le transazioni senza conto e falserebbe i report passati.
    """
    AccountService(db).delete(account_id, current_user.id)
    logger.info("account_deleted", user_id=current_user.id, account_id=account_id)
