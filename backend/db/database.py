"""
Connessione al database e gestione delle sessioni.

Il motore viene costruito a partire da un unico URL, così lo stesso codice
gira su Postgres in produzione, SQLite in sviluppo e nei test, MySQL dove
già esiste un'installazione. Le differenze fra i driver sono confinate qui.
"""
import re
from typing import Generator

import structlog
from sqlalchemy import create_engine
from sqlalchemy.orm import Session, declarative_base, sessionmaker
from sqlalchemy.pool import StaticPool

from config import settings

logger = structlog.get_logger()

DATABASE_URL = settings.resolved_database_url


def _engine_options(url: str) -> dict:
    """
    Opzioni del pool adatte al database in uso.

    SQLite non ha un vero pool di connessioni e richiede di disattivare il
    controllo sul thread di provenienza; gli altri motori vogliono invece un
    pool dimensionato e connessioni riciclate, perché i database gestiti
    chiudono le connessioni inattive senza avvisare.
    """
    if url.startswith("sqlite"):
        options = {"connect_args": {"check_same_thread": False}}
        if ":memory:" in url:
            # Un database in memoria esiste finché esiste la connessione:
            # con un pool normale ogni sessione ne vedrebbe uno diverso.
            options["poolclass"] = StaticPool
        return options

    return {
        "pool_pre_ping": True,  # verifica la connessione prima di usarla
        "pool_size": 5,
        "max_overflow": 10,
        "pool_recycle": 300,  # i piani gratuiti chiudono presto le connessioni inattive
        "pool_timeout": 30,
    }


def _safe_url(url: str) -> str:
    """URL con la password oscurata, per poterlo scrivere nei log."""
    return re.sub(r"://([^:/@]+):[^@]*@", r"://\1:****@", url)


engine = create_engine(DATABASE_URL, echo=False, **_engine_options(DATABASE_URL))

logger.info(
    "database_configured",
    url=_safe_url(DATABASE_URL),
    dialect=engine.dialect.name,
)

SessionLocal = sessionmaker(autocommit=False, autoflush=False, bind=engine)

Base = declarative_base()


def get_db() -> Generator[Session, None, None]:
    """Dipendenza FastAPI che fornisce una sessione e la chiude a fine richiesta."""
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def init_db() -> None:
    """
    Crea le tabelle mancanti.

    Serve in sviluppo e nei test. In produzione lo schema è gestito dalle
    migrazioni Alembic, che sanno anche modificare tabelle già esistenti.
    """
    # L'import registra tutti i modelli sul metadata prima della creazione.
    import models  # noqa: F401

    logger.info("database_initializing", dialect=engine.dialect.name)
    Base.metadata.create_all(bind=engine)
    logger.info("database_initialized")
