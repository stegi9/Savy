"""
User model (profiles table).
"""
from sqlalchemy import Column, String, Numeric, DateTime, Boolean, func, JSON
from sqlalchemy.orm import relationship
from db.database import Base
import uuid


class User(Base):
    __tablename__ = "profiles"
    
    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    email = Column(String(255), unique=True, nullable=False, index=True)  # For authentication
    # Ammette NULL da quando si può entrare con Google: chi ha creato
    # l'account così non ha mai scelto una password, e inventargliene una
    # finta significherebbe tenere in giro un hash che non apre niente e
    # non si può distinguere da uno vero. Chi vuole anche la password la
    # imposta dal recupero password, che accetta questi account.
    hashed_password = Column(String(255), nullable=True)  # Argon2
    # L'identificativo dell'utente presso Google (il claim «sub»). È ciò
    # che resta uguale anche se cambia l'indirizzo email, quindi è da qui
    # che si riconosce chi torna.
    google_sub = Column(String(64), unique=True, nullable=True, index=True)
    full_name = Column(String(255), nullable=False)
    # Residuo del periodo in cui esisteva un solo conto. Il saldo vero si
    # ricava ora dai conti; questo campo resta perché le installazioni
    # esistenti lo contengono e la migrazione lo usa per calcolare il saldo
    # iniziale del conto predefinito.
    current_balance = Column(Numeric(10, 2), default=0.00)
    monthly_budget = Column(Numeric(10, 2), default=2000.00)  # Global monthly budget
    currency = Column(String(3), default="EUR")
    # Notification settings
    budget_notifications = Column(Boolean, default=True)
    ai_tips_enabled = Column(Boolean, default=True)
    optimization_alerts = Column(Boolean, default=True)
    
    # Auth tokens
    refresh_token = Column(String(500), nullable=True)  # Store refresh token
    refresh_token_expires = Column(DateTime, nullable=True)
    
    # Email verification
    email_verified = Column(Boolean, default=False)
    email_verification_token = Column(String(100), nullable=True)
    email_verification_expires = Column(DateTime, nullable=True)
    
    # Password reset
    password_reset_token = Column(String(100), nullable=True)
    password_reset_expires = Column(DateTime, nullable=True)
    
    # Push notifications
    fcm_token = Column(String(255), nullable=True)  # Firebase Cloud Messaging token
    
    created_at = Column(DateTime, server_default=func.now())
    updated_at = Column(DateTime, server_default=func.now(), onupdate=func.now())
    
    # Relationships
    accounts = relationship(
        "Account", back_populates="user", cascade="all, delete-orphan",
        order_by="Account.position",
    )
    categories = relationship("UserCategory", back_populates="user", cascade="all, delete-orphan")
    transactions = relationship("Transaction", back_populates="user", cascade="all, delete-orphan")
    recurring_bills = relationship("RecurringBill", back_populates="user", cascade="all, delete-orphan")
    optimization_leads = relationship("OptimizationLead", back_populates="user", cascade="all, delete-orphan")
    # Tabella separata invece del campo refresh_token qui sotto: un utente ha
    # più dispositivi (telefono e web), e con un solo token accedere da uno
    # disconnetterebbe l'altro. Il passaggio avviene in fase 7.
    refresh_tokens = relationship("RefreshToken", back_populates="user", cascade="all, delete-orphan")
    
