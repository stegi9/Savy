"""
Category repository for user categories operations.
"""
from typing import List, Optional
from sqlalchemy.orm import Session
from models.category import UserCategory
from .base_repository import BaseRepository


class CategoryRepository(BaseRepository[UserCategory]):
    """Repository for UserCategory operations."""
    
    def __init__(self, db: Session):
        super().__init__(UserCategory, db)
    
    def get_user_categories(self, user_id: str) -> List[UserCategory]:
        """Get all categories for a user (system + custom)."""
        return self.db.query(UserCategory)\
            .filter(UserCategory.user_id == user_id)\
            .order_by(UserCategory.created_at.asc())\
            .all()
    
    def get_by_id_and_user(self, category_id: str, user_id: str) -> Optional[UserCategory]:
        """Get a category by ID and user ID (for authorization)."""
        return self.db.query(UserCategory)\
            .filter(
                UserCategory.id == category_id,
                UserCategory.user_id == user_id
            )\
            .first()
    
    def create_user_category(self, user_id: str, name: str, icon: Optional[str] = None, 
                            color: Optional[str] = None, budget_monthly: Optional[float] = None) -> UserCategory:
        """Create a new custom category."""
        return self.create({
            "user_id": user_id,
            "name": name,
            "icon": icon or "category",
            "color": color or "#6B7280",
            "budget_monthly": budget_monthly,
            "is_system": False
        })
    
    def delete_user_category(self, category_id: str, user_id: str) -> bool:
        """Delete a user category (only if not system)."""
        category = self.get_by_id_and_user(category_id, user_id)
        
        if not category:
            return False
        
        if category.is_system:
            raise ValueError("Cannot delete system categories")
        
        return self.delete(category_id)
    
    def initialize_system_categories(self, user_id: str) -> List[UserCategory]:
        """Create default system categories for a new user."""
        default_categories = [
            {"name": "Alimentari", "icon": "shopping_cart", "color": "#10B981", "is_system": True},
            {"name": "Trasporti", "icon": "directions_car", "color": "#3B82F6", "is_system": True},
            {"name": "Ristoranti", "icon": "restaurant", "color": "#F59E0B", "is_system": True},
            {"name": "Bollette", "icon": "receipt", "color": "#EF4444", "is_system": True},
            {"name": "Intrattenimento", "icon": "movie", "color": "#8B5CF6", "is_system": True},
            {"name": "Shopping", "icon": "shopping_bag", "color": "#EC4899", "is_system": True},
            {"name": "Salute", "icon": "health_and_safety", "color": "#06B6D4", "is_system": True},
            {"name": "Casa", "icon": "home", "color": "#F97316", "is_system": True},
            {"name": "Altro", "icon": "category", "color": "#6B7280", "is_system": True}
        ]
        
        created_categories = []
        for cat_data in default_categories:
            cat_data["user_id"] = user_id
            created_categories.append(self.create(cat_data))
        
        return created_categories




