"""
Conti dell'utente: conto corrente, carta, contanti, risparmio.

Il saldo non è memorizzato. Ogni conto conserva il saldo di partenza e quello
attuale si ricava sommando i movimenti: un numero mantenuto a mano si
disallinea al primo errore e da quel momento resta sbagliato in silenzio,
cosa che con più conti si moltiplica.
"""
import uuid

from sqlalchemy import Boolean, Column, Date, DateTime, ForeignKey, Integer, Numeric, String, func
from sqlalchemy.orm import relationship

from db.database import Base

# Tipi di conto. Servono a scegliere l'icona e a raggruppare: un contante e
# una carta si comportano allo stesso modo. L'unico diverso è
# l'investimento, che oltre ai soldi versati ha un valore di mercato.
ACCOUNT_TYPES = ("checking", "card", "cash", "savings", "investment", "other")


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

    # Solo per gli investimenti: quanto vale oggi il portafoglio, come lo
    # riporta il broker, e quando l'utente l'ha scritto. È l'unica cifra non
    # ricavata dai movimenti, perché i guadagni e le perdite di mercato non
    # passano da nessun movimento. Il saldo dei movimenti resta quello che
    # si è versato, e la differenza è il rendimento.
    market_value = Column(Numeric(12, 2), nullable=True)
    market_value_date = Column(Date, nullable=True)

    # Solo per i conti collegati alla banca: il saldo contabile che la
    # banca ha dichiarato all'ultima lettura, e quando l'abbiamo letto.
    #
    # Qui il principio «il saldo si ricava dai movimenti» cede il passo,
    # per la stessa ragione dell'investimento: c'è una fonte più
    # autorevole dei movimenti che Savy conosce. Un movimento scritto a
    # mano due volte, un addebito che non arriva, un saldo di partenza
    # sbagliato di qualche euro, e il conto calcolato si allontana da
    # quello vero senza che niente lo segnali. Quello della banca no.
    # Il saldo dei movimenti resta disponibile a parte: la differenza fra
    # i due è proprio l'errore da cercare.
    bank_balance = Column(Numeric(12, 2), nullable=True)
    bank_balance_at = Column(DateTime, nullable=True)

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
