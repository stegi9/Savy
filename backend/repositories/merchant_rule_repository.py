"""
Merchant Rule repository for AI learning from user corrections.
"""
from typing import Optional
from sqlalchemy.orm import Session
from models.transaction import MerchantRule
from .base_repository import BaseRepository


class MerchantRuleRepository(BaseRepository[MerchantRule]):
    """Repository for MerchantRule operations."""
    
    def __init__(self, db: Session):
        super().__init__(MerchantRule, db)
    
    def find_rule(self, user_id: str, merchant: str) -> Optional[MerchantRule]:
        """
        Trova la regola che si applica a un esercente.

        Prima la corrispondenza esatta (le regole imparate dalle correzioni
        dell'utente sono salvate così), poi quelle scritte a mano, che valgono
        per contenimento: «esselunga» copre «Esselunga Via Roma» e
        «ESSELUNGA S.P.A.». Fra più regole che contengono vince la più lunga,
        cioè la più specifica.
        """
        merchant_lower = merchant.lower().strip()
        if not merchant_lower:
            return None

        esatta = self.find_exact(user_id, merchant_lower)
        if esatta:
            return esatta

        candidate = [
            r for r in self.get_user_rules(user_id)
            if r.merchant_pattern and r.merchant_pattern in merchant_lower
        ]
        if not candidate:
            return None
        return max(candidate, key=lambda r: len(r.merchant_pattern))
    
    def find_exact(self, user_id: str, merchant: str) -> Optional[MerchantRule]:
        """La regola con esattamente questo testo, se c'è."""
        return self.db.query(MerchantRule).filter(
            MerchantRule.user_id == user_id,
            MerchantRule.merchant_pattern == merchant.lower().strip()
        ).first()

    def save_rule(self, user_id: str, merchant: str, category_id: str) -> MerchantRule:
        """
        Save or update a merchant rule.
        If rule exists, update the category. Otherwise create new.
        """
        merchant_lower = merchant.lower().strip()

        # Solo la corrispondenza esatta: con quella per contenimento, salvare
        # «coop casa» modificherebbe la regola «coop» invece di crearne una.
        existing = self.find_exact(user_id, merchant_lower)
        
        if existing:
            existing.category_id = category_id
            self.db.commit()
            self.db.refresh(existing)
            return existing
        
        return self.create({
            "user_id": user_id,
            "merchant_pattern": merchant_lower,
            "category_id": category_id
        })
    
    def get_user_rules(self, user_id: str) -> list[MerchantRule]:
        """Get all rules for a user."""
        return self.db.query(MerchantRule).filter(
            MerchantRule.user_id == user_id
        ).order_by(MerchantRule.merchant_pattern).all()

    def get_user_rule(self, user_id: str, rule_id: str) -> Optional[MerchantRule]:
        """Una regola, solo se appartiene all'utente."""
        return self.db.query(MerchantRule).filter(
            MerchantRule.user_id == user_id,
            MerchantRule.id == rule_id
        ).first()

