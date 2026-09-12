"""
Conti dell'utente: conto corrente, carta, contanti, risparmio.

Il saldo non è memorizzato. Ogni conto conserva il saldo di partenza e quello
attuale si ricava sommando i movimenti: un numero mantenuto a mano si
disallinea al primo errore e da quel momento resta sbagliato in silenzio,
cosa che con più conti si moltiplica.
"""
import uuid

from sqlalchemy import Boolean, Column, DateTime, ForeignKey, Integer, Numeric, String, func
from sqlalchemy.orm import relationship

from db.database import Base

# Tipi di conto. Servono a scegliere l'icona e a raggruppare, non cambiano
# il comportamento: un contante e una carta si comportano allo stesso modo.
ACCOUNT_TYPES = ("checking", "card", "cash", "savings", "other")


class Account(Base):
    __tablename__ = "accounts"

    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id = Column(
        String(36), ForeignKey("profiles.id", ondelete="CASCADE"), nullable=False, index=True
    )

    name = Column(String(100), nullable=False)
    account_type = Column(String(20), nullable=False, default="checking")

    # Quanto c'era sul conto prima della prima transazione registrata in Savy.
    initial_balance = Column(Numeric(12, 2), nullable=False, default=0)
    currency = Column(String(3), nullable=False, default="EUR")

    # Aspetto nella lista e nei grafici.
    color = Column(String(7), nullable=True)   # esadecimale, es. #0A84FF
    icon = Column(String(50), nullable=True)
    position = Column(Integer, nullable=False, default=0)

    # Un conto chiuso si archivia invece di cancellarlo: le transazioni
    # passate restano valide e i report storici non cambiano.
    is_archived = Column(Boolean, nullable=False, default=False)

    created_at = Column(DateTime, server_default=func.now())
    updated_at = Column(DateTime, server_default=func.now(), onupdate=func.now())

    user = relationship("User", back_populates="accounts")
    transactions = relationship(
        "Transaction",
        back_populates="account",
        foreign_keys="Transaction.account_id",
    )
