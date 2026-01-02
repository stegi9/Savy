"""
Transaction repository for transaction operations.
"""
from typing import List, Optional
from datetime import date
from sqlalchemy.orm import Session
from sqlalchemy import func
from models.transaction import Transaction
from .base_repository import BaseRepository


class TransactionRepository(BaseRepository[Transaction]):
    """Repository for Transaction operations."""
    
    def __init__(self, db: Session):
        super().__init__(Transaction, db)
    
    def get_user_transactions(self, user_id: str, limit: int = 50) -> List[Transaction]:
        """Get user transactions ordered by date (most recent first)."""
        return self.db.query(Transaction)\
            .filter(Transaction.user_id == user_id)\
            .order_by(Transaction.transaction_date.desc())\
            .limit(limit)\
            .all()
    
    def get_transactions_by_date_range(self, user_id: str, start_date: date, end_date: date) -> List[Transaction]:
        """Get transactions within a date range."""
        return self.db.query(Transaction)\
            .filter(
                Transaction.user_id == user_id,
                Transaction.transaction_date >= start_date,
                Transaction.transaction_date <= end_date
            )\
            .order_by(Transaction.transaction_date.desc())\
            .all()
    
    def get_spending_by_category(self, user_id: str, start_date: date, end_date: date) -> List[dict]:
        """Get spending grouped by category for a date range."""
        results = self.db.query(
            Transaction.category,
            Transaction.subcategory,
            func.sum(Transaction.amount).label('total_spent')
        ).filter(
            Transaction.user_id == user_id,
            Transaction.transaction_date >= start_date,
            Transaction.transaction_date <= end_date
        ).group_by(Transaction.category, Transaction.subcategory).all()
        
        return [
            {
                "category": row.category,
                "subcategory": row.subcategory,
                "total_spent": float(row.total_spent)
            }
            for row in results
        ]


