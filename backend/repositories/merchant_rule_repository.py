"""
Merchant Rule repository for AI learning from user corrections.
"""
from typing import Optional
from sqlalchemy import func, or_
from sqlalchemy.orm import Session
from models.transaction import MerchantRule, Transaction
from utils.esercenti import chiave_esercente, contiene, generica, normalizza
from .base_repository import BaseRepository


class MerchantRuleRepository(BaseRepository[MerchantRule]):
    """Repository for MerchantRule operations."""
    
    def __init__(self, db: Session):
        super().__init__(MerchantRule, db)
    
    def find_rule(self, user_id: str, merchant: str) -> Optional[MerchantRule]:
        """
        Trova la regola che si applica a un esercente.

        Prima la corrispondenza esatta, poi per contenimento a inizio parola:
        «esselunga» copre «Esselunga Via Roma» e «PAGAMENTO POS ESSELUNGA»,
        ma «esso» non copre «presso». Fra più regole che contengono vince la
        più lunga, cioè la più specifica.
        """
        merchant_lower = normalizza(merchant)
        if not merchant_lower:
            return None

        # Una regola generica, salvata prima che si riconoscessero, non vale:
        # «bonifico disposto a» metterebbe ogni bonifico nella stessa
        # categoria.
        esatta = self.find_exact(user_id, merchant_lower)
        if esatta and not generica(esatta.merchant_pattern):
            return esatta

        # Anche sul nome ripulito dalla causale: in «BAR 1234 CENTRALE» la
        # regola «bar centrale» non compare di seguito.
        testo = f"{merchant_lower} | {chiave_esercente(merchant)}"
        candidate = [
            r for r in self.get_user_rules(user_id)
            if r.merchant_pattern
            and not generica(r.merchant_pattern)
            and contiene(testo, r.merchant_pattern)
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
    
    def learn_rule(
        self, user_id: str, merchant: str, category_id: str
    ) -> Optional[MerchantRule]:
        """
        La regola che nasce da una correzione dell'utente, o None.

        Si salva sull'esercente, non sulla causale: «PAGAMENTO POS … PRESSO
        ELITE SUPERMERCATI» diventa «elite supermercati», che vale anche per
        la spesa della settimana dopo, con data e importo diversi.

        Niente regola se il nome non dice chi è («BONIFICO DISPOSTO A»): la
        scelta vale solo per quel movimento.
        """
        chiave = chiave_esercente(merchant)
        if generica(chiave) or generica(merchant):
            return None
        return self.save_rule(user_id, chiave, category_id)

    def apply_to_similar(
        self,
        user_id: str,
        rule: MerchantRule,
        category,
        previous_category_id: Optional[str],
        exclude_id: str,
    ) -> int:
        """
        Estende una correzione ai movimenti già presenti dello stesso esercente.

        Solo a quelli ancora senza categoria o nella stessa categoria che
        aveva il movimento corretto: erano sbagliati allo stesso modo. Uno
        che l'utente ha messo altrove resta dov'è, e così quelli che una
        regola più specifica manda da un'altra parte.
        """
        tipo = category.category_type or "expense"
        filtro_categoria = Transaction.category_id.is_(None)
        if previous_category_id and previous_category_id != category.id:
            filtro_categoria = or_(
                filtro_categoria, Transaction.category_id == previous_category_id
            )
        # Una prima scrematura in SQL, sulla parola più lunga della regola;
        # il confronto vero lo fa find_rule.
        parola = max(rule.merchant_pattern.split(), key=len)
        candidati = self.db.query(Transaction).filter(
            Transaction.user_id == user_id,
            Transaction.id != exclude_id,
            Transaction.transaction_type == tipo,
            filtro_categoria,
            func.lower(Transaction.merchant).contains(parola),
        ).all()

        aggiornati = 0
        for t in candidati:
            trovata = self.find_rule(user_id, t.merchant or "")
            if trovata is None or trovata.id != rule.id:
                continue
            t.category_id = category.id
            t.category = category.name
            t.needs_review = False
            aggiornati += 1
        if aggiornati:
            self.db.commit()
        return aggiornati

    def examples(self, user_id: str, limit: int = 40) -> list[tuple[str, str]]:
        """
        Le regole più recenti come coppie (esercente, category_id).

        Servono da esempi al modello: sono scelte dell'utente, quindi
        affidabili, a differenza delle categorie già assegnate ai movimenti,
        che possono essere proprio gli errori da correggere.
        """
        regole = (
            self.db.query(MerchantRule)
            .filter(MerchantRule.user_id == user_id)
            .order_by(MerchantRule.created_at.desc())
            .limit(limit)
            .all()
        )
        return [
            (r.merchant_pattern, r.category_id)
            for r in regole
            if not generica(r.merchant_pattern)
        ]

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

