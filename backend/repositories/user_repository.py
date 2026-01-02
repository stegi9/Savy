"""
User repository for profile operations.
"""
from typing import Optional
from sqlalchemy.orm import Session
from models.user import User
from .base_repository import BaseRepository


class UserRepository(BaseRepository[User]):
    """Repository for User/Profile operations."""
    
    def __init__(self, db: Session):
        super().__init__(User, db)
    
    def get_by_id(self, user_id: str) -> Optional[User]:
        """Get user by ID."""
        return super().get_by_id(user_id)
    
    def create_demo_user(self) -> User:
        """Create or get demo user."""
        demo_uuid = "00000000-0000-0000-0000-000000000001"
        existing = self.get_by_id(demo_uuid)
        
        if existing:
            return existing
        
        return self.create({
            "id": demo_uuid,
            "full_name": "Demo User",
            "current_balance": 1500.00,
            "currency": "EUR"
        })
    
    def update_balance(self, user_id: str, new_balance: float) -> Optional[User]:
        """Update user's current balance."""
        return self.update(user_id, {"current_balance": new_balance})



