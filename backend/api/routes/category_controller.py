"""
Category controller (FastAPI router).
"""
from fastapi import APIRouter, Depends, HTTPException, status
from sqlalchemy.orm import Session
from typing import List
from db.database import get_db
from services.category_service import CategoryService
from schemas import UserCategoryCreate, UserCategoryUpdate, UserCategoryResponse
import structlog

logger = structlog.get_logger()

router = APIRouter(prefix="/categories", tags=["Categories"])

# Demo user UUID
DEMO_USER_UUID = "00000000-0000-0000-0000-000000000001"


@router.get("", response_model=List[UserCategoryResponse])
async def get_categories(db: Session = Depends(get_db)):
    """
    Get all categories for the current user.
    
    Returns both system categories and user-defined custom categories.
    """
    user_id = DEMO_USER_UUID  # TODO: Get from JWT token
    
    logger.info("get_categories_request", user_id=user_id)
    
    try:
        service = CategoryService(db)
        categories = service.get_all_categories(user_id)
        return categories
        
    except Exception as e:
        logger.error("get_categories_failed", error=str(e))
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Errore nel recupero categorie: {str(e)}"
        )


@router.post("", response_model=UserCategoryResponse)
async def create_category(request: UserCategoryCreate, db: Session = Depends(get_db)):
    """
    Create a new custom category for the user.
    """
    user_id = DEMO_USER_UUID  # TODO: Get from JWT token
    
    logger.info("create_category_request", user_id=user_id, category_name=request.name)
    
    try:
        service = CategoryService(db)
        new_category = service.create_category(
            user_id=user_id,
            name=request.name,
            icon=request.icon,
            color=request.color,
            budget_monthly=request.budget_monthly
        )
        
        return new_category
        
    except Exception as e:
        logger.error("create_category_failed", error=str(e))
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Errore nella creazione categoria: {str(e)}"
        )


@router.put("/{category_id}", response_model=UserCategoryResponse)
async def update_category(category_id: str, request: UserCategoryUpdate, db: Session = Depends(get_db)):
    """
    Update an existing category.
    """
    user_id = DEMO_USER_UUID  # TODO: Get from JWT token
    
    logger.info("update_category_request", user_id=user_id, category_id=category_id)
    
    try:
        service = CategoryService(db)
        updated_category = service.update_category(
            category_id=category_id,
            user_id=user_id,
            name=request.name,
            icon=request.icon,
            color=request.color,
            budget_monthly=request.budget_monthly
        )
        
        if not updated_category:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Categoria non trovata"
            )
        
        return updated_category
        
    except HTTPException:
        raise
    except Exception as e:
        logger.error("update_category_failed", error=str(e))
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Errore nell'aggiornamento categoria: {str(e)}"
        )


@router.delete("/{category_id}")
async def delete_category(category_id: str, db: Session = Depends(get_db)):
    """
    Delete a custom category (system categories cannot be deleted).
    """
    user_id = DEMO_USER_UUID  # TODO: Get from JWT token
    
    logger.info("delete_category_request", user_id=user_id, category_id=category_id)
    
    try:
        service = CategoryService(db)
        success = service.delete_category(category_id, user_id)
        
        if not success:
            raise HTTPException(
                status_code=status.HTTP_404_NOT_FOUND,
                detail="Categoria non trovata"
            )
        
        return {"success": True, "message": "Categoria eliminata con successo"}
        
    except ValueError as e:
        logger.error("delete_category_failed", error=str(e))
        raise HTTPException(
            status_code=status.HTTP_400_BAD_REQUEST,
            detail=str(e)
        )
    except HTTPException:
        raise
    except Exception as e:
        logger.error("delete_category_failed", error=str(e))
        raise HTTPException(
            status_code=status.HTTP_500_INTERNAL_SERVER_ERROR,
            detail=f"Errore nell'eliminazione categoria: {str(e)}"
        )


