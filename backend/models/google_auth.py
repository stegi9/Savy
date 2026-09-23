"""
Accessi con Google in corso.

Il percorso ha lo stesso problema del collegamento alla banca: l'utente
esce dall'app, va su un sito che non è nostro e torna su una pagina del
backend, mentre l'app aspetta da un'altra parte. I due momenti sono due
richieste diverse, spesso su browser diversi, e serve una riga che li
tenga insieme.

Qui però in ballo c'è la sessione di Savy, non la lettura di un conto:
chi riuscisse a leggere questa riga entrerebbe come l'utente. Per questo
lo `state`, che viaggia negli indirizzi e finisce nella cronologia del
browser, non basta a ritirare i token: serve anche un segreto che è nato
nell'app e non è mai comparso in un URL.
"""
import hashlib
import secrets
from datetime import datetime

from sqlalchemy import Boolean, Column, DateTime, ForeignKey, String

from db.database import Base


def nuovo_segreto() -> str:
    """Il segreto che l'app conserva per ritirare la sessione."""
    return secrets.token_urlsafe(32)


def impronta(segreto: str) -> str:
    """Come il segreto viene conservato: in chiaro non serve a nessuno."""
    return hashlib.sha256(segreto.encode("utf-8")).hexdigest()


class GoogleAuthRequest(Base):
    """Un accesso con Google iniziato e non ancora concluso."""

    __tablename__ = "google_auth_requests"

    state = Column(String(64), primary_key=True)
    # SHA-256 del segreto generato all'avvio e restituito solo all'app.
    poll_hash = Column(String(64), nullable=False)
    # Etichetta della sessione nell'elenco dei dispositivi: si sceglie
    # all'avvio, perché al ritorno risponde il browser e non l'app.
    device_name = Column(String(100), nullable=True)
    # Valorizzato quando Google ha confermato chi è l'utente. I token non
    # si creano qui ma quando l'app li ritira: una sessione che nessuno ha
    # ancora in mano è una sessione che non deve esistere.
    user_id = Column(
        String(36), ForeignKey("profiles.id", ondelete="CASCADE"), nullable=True
    )
    error = Column(String(255), nullable=True)
    # Vero se l'account è nato con questo accesso: l'app lo usa per
    # accompagnare il nuovo utente nei primi passi.
    new_user = Column(Boolean, nullable=False, default=False)
    created_at = Column(DateTime, default=datetime.utcnow, nullable=False)
