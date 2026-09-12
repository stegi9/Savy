"""
Ambiente di esecuzione delle migrazioni Alembic.

L'URL del database non è scritto in alembic.ini: viene preso dalla stessa
configurazione che usa l'applicazione, così non esistono due fonti di verità
che possono divergere e un deploy non può migrare il database sbagliato.
"""
import os
import sys
from logging.config import fileConfig

from alembic import context
from sqlalchemy import engine_from_config, pool

# Rende importabili i moduli del backend quando alembic parte dalla sua cartella.
sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from config import settings  # noqa: E402
from db.database import Base  # noqa: E402
import models  # noqa: E402,F401  (l'import registra i modelli sul metadata)

config = context.config
config.set_main_option("sqlalchemy.url", settings.resolved_database_url)

if config.config_file_name is not None:
    fileConfig(config.config_file_name)

target_metadata = Base.metadata


def run_migrations_offline() -> None:
    """Genera l'SQL senza connettersi, utile per rivedere una migrazione."""
    context.configure(
        url=settings.resolved_database_url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
        compare_type=True,
    )
    with context.begin_transaction():
        context.run_migrations()


def run_migrations_online() -> None:
    """Applica le migrazioni sul database configurato."""
    connectable = engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )

    with connectable.connect() as connection:
        context.configure(
            connection=connection,
            target_metadata=target_metadata,
            # Rileva anche i cambi di tipo di colonna, non solo le colonne
            # aggiunte o rimosse.
            compare_type=True,
            # SQLite non sa modificare una colonna esistente: Alembic aggira
            # il limite ricreando la tabella. Senza questo, le migrazioni
            # funzionerebbero su Postgres e fallirebbero in sviluppo.
            render_as_batch=connection.dialect.name == "sqlite",
        )
        with context.begin_transaction():
            context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    run_migrations_online()
