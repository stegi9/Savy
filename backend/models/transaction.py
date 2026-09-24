"""
Transaction model.
"""
from sqlalchemy import Column, String, Numeric, Date, DateTime, ForeignKey, Boolean, Text, Float, func, JSON
from sqlalchemy.orm import relationship
from db.database import Base
import uuid


class Transaction(Base):
    __tablename__ = "transactions"
    
    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id = Column(String(36), ForeignKey("profiles.id", ondelete="CASCADE"), nullable=False, index=True)
    # Identificativo della transazione presso l'origine da cui è stata
    # importata: serve a non reinserire la stessa riga se lo stesso estratto
    # conto viene caricato due volte.
    provider_transaction_id = Column(String(100), nullable=True, index=True)
    category_id = Column(String(36), ForeignKey("user_categories.id", ondelete="SET NULL"), nullable=True, index=True)
    # Conto su cui il movimento incide. Ammette NULL solo per le transazioni
    # create prima dell'introduzione dei conti: la migrazione le assegna
    # tutte a un conto predefinito, quindi in pratica è sempre valorizzato.
    account_id = Column(
        String(36), ForeignKey("accounts.id", ondelete="SET NULL"), nullable=True, index=True
    )

    amount = Column(Numeric(10, 2), nullable=False)
    currency = Column(String(3), default="EUR")
    # "expense", "income" oppure "transfer".
    transaction_type = Column(String(20), default="expense")

    # Conto di destinazione, valorizzato solo per i trasferimenti.
    #
    # Un trasferimento è UNA riga sola, non due movimenti collegati: due righe
    # possono sfasarsi, se ne cancella una e i conti non tornano più. Qui
    # l'importo esce da account_id ed entra in transfer_account_id, e le due
    # cose non possono esistere separatamente.
    transfer_account_id = Column(
        String(36), ForeignKey("accounts.id", ondelete="SET NULL"), nullable=True
    )
    category = Column(String(100), nullable=True)  # Kept for legacy/fallback
    subcategory = Column(String(100), nullable=True)
    merchant = Column(String(255), nullable=True)
    description = Column(Text, nullable=True)
    transaction_date = Column(Date, nullable=False)
    
    # AI Categorization fields
    ai_confidence = Column(Float, nullable=True)
    ai_context = Column(Text, nullable=True)
    extra_data = Column(JSON, nullable=True)
    needs_review = Column(Boolean, default=False)
    # Quando l'utente l'ha guardato e gli va bene così. needs_review è il
    # dubbio della categorizzazione; questo è l'occhio dell'utente: i
    # movimenti arrivati dalla banca o da un file nascono senza, quelli
    # scritti a mano lo hanno già, perché chi li scrive li ha visti.
    reviewed_at = Column(DateTime, nullable=True)
    
    created_at = Column(DateTime, server_default=func.now())
    updated_at = Column(DateTime, server_default=func.now(), onupdate=func.now())
    
    # Relationships
    user = relationship("User", back_populates="transactions")
    category_rel = relationship("UserCategory", backref="transactions")
    # foreign_keys esplicito: verso accounts partono due chiavi, e senza
    # indicarlo SQLAlchemy non sa quale relazione stia descrivendo.
    account = relationship(
        "Account", back_populates="transactions", foreign_keys=[account_id]
    )
    transfer_account = relationship("Account", foreign_keys=[transfer_account_id])
    


class MerchantRule(Base):
    """
    Stores user corrections for merchant categorization.
    When a user corrects a category, we save the rule to use next time.
    """
    __tablename__ = "merchant_rules"
    
    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id = Column(String(36), ForeignKey("profiles.id", ondelete="CASCADE"), nullable=False, index=True)
    category_id = Column(String(36), ForeignKey("user_categories.id", ondelete="CASCADE"), nullable=False)
    merchant_pattern = Column(String(255), nullable=False)  # Lowercase merchant name
    
    created_at = Column(DateTime, server_default=func.now())
    updated_at = Column(DateTime, server_default=func.now(), onupdate=func.now())
    
    # Relationships
    user = relationship("User")
    category = relationship("UserCategory")
    
