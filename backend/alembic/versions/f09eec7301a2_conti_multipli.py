"""conti multipli

Introduce la tabella dei conti e collega le transazioni.

La parte delicata non è lo schema ma il travaso: chi usa già Savy ha un
saldo e uno storico di movimenti, e dopo questa migrazione deve ritrovarli
identici. Per ogni utente viene quindi creato un conto predefinito a cui
vengono assegnate tutte le transazioni esistenti.

Il saldo iniziale di quel conto non è il saldo attuale dell'utente: dato che
il saldo corrente si ricava sommando i movimenti, mettere lì il saldo attuale
significherebbe contare due volte lo storico. Si scrive invece
    saldo attuale − (entrate − uscite già registrate)
cioè quanto c'era sul conto prima del primo movimento in archivio, così che
il saldo ricalcolato coincida con quello che l'utente vedeva prima.

Revision ID: f09eec7301a2
Revises: 46c8f4b3c0df
"""
import uuid
from decimal import Decimal
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "f09eec7301a2"
down_revision: Union[str, Sequence[str], None] = "46c8f4b3c0df"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    # ------------------------------------------------------------------
    # Schema
    # ------------------------------------------------------------------
    op.create_table(
        "accounts",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("name", sa.String(length=100), nullable=False),
        sa.Column("account_type", sa.String(length=20), nullable=False,
                  server_default="checking"),
        sa.Column("initial_balance", sa.Numeric(precision=12, scale=2),
                  nullable=False, server_default="0"),
        sa.Column("currency", sa.String(length=3), nullable=False, server_default="EUR"),
        sa.Column("color", sa.String(length=7), nullable=True),
        sa.Column("icon", sa.String(length=50), nullable=True),
        sa.Column("position", sa.Integer(), nullable=False, server_default="0"),
        sa.Column("is_archived", sa.Boolean(), nullable=False, server_default=sa.false()),
        sa.Column("created_at", sa.DateTime(), server_default=sa.func.now(), nullable=True),
        sa.Column("updated_at", sa.DateTime(), server_default=sa.func.now(), nullable=True),
        sa.ForeignKeyConstraint(["user_id"], ["profiles.id"],
                                name="fk_accounts_user", ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id", name="pk_accounts"),
    )
    op.create_index("ix_accounts_user_id", "accounts", ["user_id"])

    # I vincoli vengono nominati esplicitamente: senza nome il downgrade non
    # saprebbe quale rimuovere, ed è il motivo per cui la versione generata
    # automaticamente non era eseguibile all'indietro.
    with op.batch_alter_table("transactions") as batch:
        batch.add_column(sa.Column("account_id", sa.String(length=36), nullable=True))
        batch.add_column(sa.Column("transfer_account_id", sa.String(length=36), nullable=True))
        batch.create_index("ix_transactions_account_id", ["account_id"])
        batch.create_foreign_key(
            "fk_transactions_account", "accounts", ["account_id"], ["id"], ondelete="SET NULL"
        )
        batch.create_foreign_key(
            "fk_transactions_transfer_account", "accounts",
            ["transfer_account_id"], ["id"], ondelete="SET NULL",
        )

    # ------------------------------------------------------------------
    # Travaso dei dati esistenti
    # ------------------------------------------------------------------
    conn = op.get_bind()

    utenti = conn.execute(
        sa.text("SELECT id, current_balance, currency FROM profiles")
    ).fetchall()

    for utente in utenti:
        user_id = utente[0]
        saldo_attuale = Decimal(str(utente[1] or 0))
        valuta = utente[2] or "EUR"

        # Quanto hanno già spostato le transazioni in archivio.
        movimenti = conn.execute(
            sa.text(
                """
                SELECT
                    COALESCE(SUM(CASE WHEN transaction_type = 'income'
                                      THEN amount ELSE 0 END), 0),
                    COALESCE(SUM(CASE WHEN transaction_type = 'expense'
                                      THEN amount ELSE 0 END), 0)
                FROM transactions
                WHERE user_id = :uid
                """
            ),
            {"uid": user_id},
        ).fetchone()

        entrate = Decimal(str(movimenti[0] or 0))
        uscite = Decimal(str(movimenti[1] or 0))
        saldo_iniziale = saldo_attuale - (entrate - uscite)

        account_id = str(uuid.uuid4())
        conn.execute(
            sa.text(
                """
                INSERT INTO accounts
                    (id, user_id, name, account_type, initial_balance, currency,
                     color, icon, position, is_archived)
                VALUES
                    (:id, :uid, :nome, 'checking', :saldo, :valuta,
                     '#0A84FF', 'account_balance', 0, :archiviato)
                """
            ),
            {
                "id": account_id,
                "uid": user_id,
                "nome": "Conto principale",
                "saldo": str(saldo_iniziale),
                "valuta": valuta,
                "archiviato": False,
            },
        )

        conn.execute(
            sa.text(
                "UPDATE transactions SET account_id = :aid "
                "WHERE user_id = :uid AND account_id IS NULL"
            ),
            {"aid": account_id, "uid": user_id},
        )


def downgrade() -> None:
    # Le transazioni restano: si perde solo l'informazione su quale conto le
    # ospitava, che senza la tabella dei conti non significherebbe nulla.
    with op.batch_alter_table("transactions") as batch:
        batch.drop_constraint("fk_transactions_transfer_account", type_="foreignkey")
        batch.drop_constraint("fk_transactions_account", type_="foreignkey")
        batch.drop_index("ix_transactions_account_id")
        batch.drop_column("transfer_account_id")
        batch.drop_column("account_id")

    op.drop_index("ix_accounts_user_id", table_name="accounts")
    op.drop_table("accounts")
