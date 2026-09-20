"""accesso con google

Tre cose, tutte perché ora si può entrare anche con Google.

`profiles.hashed_password` diventa facoltativa: chi entra con Google non
sceglie nessuna password, e riempire la colonna con un valore finto
significherebbe tenere in giro un hash che non apre niente e non si
distingue da uno vero.

`profiles.google_sub` è l'identificativo dell'utente presso Google. Serve
perché l'indirizzo email può cambiare, mentre quello no: è da lì che si
riconosce chi torna.

`google_auth_requests` tiene insieme i due momenti di un accesso — la
pagina di Google, che risponde al browser, e l'app che aspetta altrove.

Revision ID: e5b7c1d3f8a4
Revises: c9e4b6d8f0a1
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "e5b7c1d3f8a4"
down_revision: Union[str, Sequence[str], None] = "c9e4b6d8f0a1"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("profiles", schema=None) as batch_op:
        batch_op.alter_column(
            "hashed_password",
            existing_type=sa.String(length=255),
            nullable=True,
        )
        batch_op.add_column(sa.Column("google_sub", sa.String(length=64), nullable=True))
        batch_op.create_index(
            "ix_profiles_google_sub", ["google_sub"], unique=True
        )

    op.create_table(
        "google_auth_requests",
        sa.Column("state", sa.String(length=64), primary_key=True),
        sa.Column("poll_hash", sa.String(length=64), nullable=False),
        sa.Column("device_name", sa.String(length=100), nullable=True),
        sa.Column("user_id", sa.String(length=36), nullable=True),
        sa.Column("error", sa.String(length=255), nullable=True),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["profiles.id"], ondelete="CASCADE"),
    )


def downgrade() -> None:
    op.drop_table("google_auth_requests")

    with op.batch_alter_table("profiles", schema=None) as batch_op:
        batch_op.drop_index("ix_profiles_google_sub")
        batch_op.drop_column("google_sub")
        # Tornare indietro con una password vuota non è possibile: la
        # colonna torna obbligatoria solo se nessuno è entrato con Google.
        batch_op.alter_column(
            "hashed_password",
            existing_type=sa.String(length=255),
            nullable=False,
        )
