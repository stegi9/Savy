"""
Controller (API Router) for transactions.
"""
from fastapi import APIRouter, Depends, HTTPException, Body
from sqlalchemy.orm import Session
from pydantic import BaseModel, Field
from typing import Optional, List
from datetime import date
import structlog

from db.database import get_db
from repositories.transaction_repository import TransactionRepository
from services.llm_service import categorize_with_ai
from schemas import StandardResponse
from api.dependencies.auth import get_current_user
from models.user import User

logger = structlog.get_logger()

router = APIRouter(prefix="/transactions", tags=["transactions"])


class TransactionCreateRequest(BaseModel):
    """Request to create a transaction."""
    merchant: str = Field(..., description="Merchant/store name")
    amount: float = Field(..., description="Transaction amount")
    description: Optional[str] = Field(None, description="Transaction description")
    date: str = Field(..., description="Transaction date (YYYY-MM-DD)")
    auto_categorize: bool = Field(True, description="Auto-categorize with AI")


class TransactionResponse(BaseModel):
    """Transaction with category."""
    id: str
    user_id: str
    merchant: str
    amount: float
    category_id: Optional[str]
    category_name: Optional[str]
    description: Optional[str]
    date: str
    ai_confidence: Optional[float]
    needs_review: bool
    created_at: str


@router.post("/", response_model=StandardResponse)
async def create_transaction(
    request: TransactionCreateRequest = Body(...),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    """
    Create a new transaction with optional AI categorization.
    
    - **merchant**: Merchant/store name
    - **amount**: Transaction amount
    - **auto_categorize**: Whether to use AI to categorize (default: true)
    """
    try:
        logger.info(
            "create_transaction_request",
            user_id=current_user.id,
            merchant=request.merchant,
            amount=request.amount
        )
        
        transaction_repo = TransactionRepository(db)
        
        # AI Categorization
        category_id = None
        category_name = None
        ai_confidence = None
        needs_review = False
        
        if request.auto_categorize:
            try:
                ai_result = await categorize_with_ai(
                    merchant=request.merchant,
                    amount=request.amount,
                    description=request.description or ""
                )
                
                category_name = ai_result.get('category')
                ai_confidence = ai_result.get('confidence', 0.0)
                needs_review = ai_result.get('needs_review', False)
                
                # Find matching category_id (simplified, in production use proper matching)
                # TODO: Match AI category to user's custom categories
                
                logger.info(
                    "transaction_categorized_by_ai",
                    merchant=request.merchant,
                    category=category_name,
                    confidence=ai_confidence
                )
                
            except Exception as e:
                logger.warning(
                    "ai_categorization_failed",
                    error=str(e),
                    merchant=request.merchant
                )
                # Continue without categorization
        
        # Create transaction
        transaction = transaction_repo.create_transaction(
            user_id=current_user.id,
            merchant=request.merchant,
            amount=request.amount,
            category_id=category_id,
            category=category_name,
            description=request.description,
            date=date.fromisoformat(request.date),
            ai_confidence=ai_confidence,
            needs_review=needs_review
        )
        
        logger.info(
            "transaction_created",
            transaction_id=transaction.id,
            user_id=current_user.id
        )
        
        return {
            "success": True,
            "data": {
                "id": transaction.id,
                "user_id": transaction.user_id,
                "merchant": transaction.merchant,
                "amount": float(transaction.amount),
                "category_id": transaction.category_id,
                "category_name": transaction.category or category_name,
                "description": transaction.description,
                "date": transaction.date.isoformat(),
                "ai_confidence": transaction.ai_confidence,
                "needs_review": transaction.needs_review,
                "created_at": transaction.created_at.isoformat()
            },
            "message": "Transazione creata con successo"
        }
        
    except Exception as e:
        logger.error(
            "create_transaction_failed",
            error=str(e),
            user_id=current_user.id
        )
        raise HTTPException(
            status_code=500,
            detail=f"Errore nella creazione della transazione: {str(e)}"
        )


@router.get("/", response_model=StandardResponse)
async def get_user_transactions(
    limit: int = 50,
    needs_review: Optional[bool] = None,
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    """
    Get user's transactions.
    
    - **limit**: Maximum number of transactions to return
    - **needs_review**: Filter by transactions that need manual review
    """
    try:
        logger.info("get_transactions_request", user_id=current_user.id)
        
        transaction_repo = TransactionRepository(db)
        transactions = transaction_repo.get_user_transactions(
            user_id=current_user.id,
            limit=limit,
            needs_review=needs_review
        )
        
        result = []
        for t in transactions:
            result.append({
                "id": t.id,
                "user_id": t.user_id,
                "merchant": t.merchant,
                "amount": float(t.amount),
                "category_id": t.category_id,
                "category": t.category,
                "category_name": t.category,  # Alias for Flutter compatibility
                "description": t.description,
                "date": t.date.isoformat(),
                "ai_confidence": t.ai_confidence,
                "needs_review": t.needs_review,
                "created_at": t.created_at.isoformat()
            })
        
        logger.info(
            "transactions_retrieved",
            user_id=current_user.id,
            count=len(result)
        )
        
        return {
            "success": True,
            "data": {
                "transactions": result,
                "count": len(result)
            }
        }
        
    except Exception as e:
        logger.error(
            "get_transactions_failed",
            error=str(e),
            user_id=current_user.id
        )
        raise HTTPException(
            status_code=500,
            detail=f"Errore nel recupero delle transazioni: {str(e)}"
        )


@router.patch("/{transaction_id}/category", response_model=StandardResponse)
async def update_transaction_category(
    transaction_id: str,
    category_id: str = Body(..., embed=True),
    db: Session = Depends(get_db),
    current_user: User = Depends(get_current_user)
):
    """
    Update transaction category (manual override after AI suggestion).
    
    - **transaction_id**: The transaction ID
    - **category_id**: The new category ID
    """
    try:
        logger.info(
            "update_transaction_category_request",
            transaction_id=transaction_id,
            category_id=category_id,
            user_id=current_user.id
        )
        
        transaction_repo = TransactionRepository(db)
        transaction = transaction_repo.update_transaction_category(
            transaction_id=transaction_id,
            category_id=category_id
        )
        
        logger.info(
            "transaction_category_updated",
            transaction_id=transaction_id
        )
        
        return {
            "success": True,
            "data": {
                "id": transaction.id,
                "category_id": transaction.category_id
            },
            "message": "Categoria aggiornata"
        }
        
    except Exception as e:
        logger.error(
            "update_transaction_category_failed",
            error=str(e),
            transaction_id=transaction_id
        )
        raise HTTPException(
            status_code=500,
            detail=f"Errore nell'aggiornamento della categoria: {str(e)}"
        )


