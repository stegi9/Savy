"""
Collegamenti alla banca tramite Enable Banking.

Qui non c'è nessun segreto: l'ID dell'applicazione e la chiave privata
restano sul dispositivo dell'utente, e una sessione senza la chiave che
l'ha aperta non permette di leggere niente.
"""
import uuid
from datetime import datetime

from sqlalchemy import Boolean, Column, Date, DateTime, ForeignKey, String, true
from sqlalchemy.orm import relationship

from db.database import Base


class BankAuthRequest(Base):
    """
    Un'autorizzazione in corso.

    La banca rimanda l'utente al backend con un codice; l'app, quando torna
    in primo piano, lo ritira con lo stato che conosce solo lei. Serve una
    riga perché i due momenti avvengono in richieste diverse, e spesso su
    un browser diverso dall'app.
    """

    __tablename__ = "bank_auth_requests"

    state = Column(String(64), primary_key=True)
    user_id = Column(
        String(36), ForeignKey("profiles.id", ondelete="CASCADE"), nullable=False, index=True
    )
    aspsp_name = Column(String(100), nullable=False)
    aspsp_country = Column(String(2), nullable=False)
    code = Column(String(512), nullable=True)
    error = Column(String(255), nullable=True)
    # Valorizzato quando il collegamento è stato completato. La riga resta
    # (sparisce da sola dopo un'ora) perché l'app può chiedere l'esito più
    # di una volta: dopo un riavvio, o da due controlli ravvicinati. Se la
    # riga venisse cancellata, la seconda richiesta risponderebbe «scaduto»
    # a un collegamento riuscito. Niente chiave esterna: il collegamento
    # può essere sostituito da un rinnovo, e questa riga non deve impedirlo.
    connection_id = Column(String(36), nullable=True)
    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)


class BankConnection(Base):
    """Il consenso dato a una banca: vale fino a valid_until."""

    __tablename__ = "bank_connections"

    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    user_id = Column(
        String(36), ForeignKey("profiles.id", ondelete="CASCADE"), nullable=False, index=True
    )
    session_id = Column(String(64), nullable=False)
    aspsp_name = Column(String(100), nullable=False)
    aspsp_country = Column(String(2), nullable=False)
    valid_until = Column(DateTime, nullable=False)
    last_synced_at = Column(DateTime, nullable=True)
    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)

    links = relationship(
        "BankAccountLink",
        back_populates="connection",
        cascade="all, delete-orphan",
        order_by="BankAccountLink.name",
    )


class BankAccountLink(Base):
    """Un conto della banca e il conto di Savy in cui finiscono i movimenti."""

    __tablename__ = "bank_account_links"

    id = Column(String(36), primary_key=True, default=lambda: str(uuid.uuid4()))
    connection_id = Column(
        String(36),
        ForeignKey("bank_connections.id", ondelete="CASCADE"),
        nullable=False,
        index=True,
    )
    user_id = Column(
        String(36), ForeignKey("profiles.id", ondelete="CASCADE"), nullable=False, index=True
    )
    # Identificativo del conto dentro la sessione di Enable Banking.
    uid = Column(String(64), nullable=False)
    iban = Column(String(34), nullable=True)
    name = Column(String(140), nullable=True)
    currency = Column(String(3), nullable=True)
    # Stabile fra una sessione e l'altra: quando il consenso si rinnova, è
    # ciò che permette di ritrovare a quale conto di Savy era abbinato.
    identification_hash = Column(String(255), nullable=True)
    # Vuoto finché l'utente non sceglie: senza abbinamento non si importa.
    account_id = Column(
        String(36), ForeignKey("accounts.id", ondelete="SET NULL"), nullable=True, index=True
    )
    last_synced_on = Column(Date, nullable=True)
    # Se il saldo del conto di Savy deve seguire quello dichiarato dalla
    # banca. Acceso di norma; si spegne quando la banca riporta un numero
    # che non è il saldo del conto — certe carte di credito danno il
    # debito con il segno rovesciato, o il plafond residuo.
    use_balance = Column(Boolean, nullable=False, default=True, server_default=true())

    connection = relationship("BankConnection", back_populates="links")
