"""ordine delle categorie

`user_categories.position` tiene l'ordine scelto dall'utente, come già
`accounts.position` per i conti. Le categorie esistenti partono nell'ordine
in cui si vedevano finora, quello di creazione.

Revision ID: a8d2f4b6c1e3
Revises: f2c4e6a8b0d1
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "a8d2f4b6c1e3"
down_revision: Union[str, Sequence[str], None] = "f2c4e6a8b0d1"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("user_categories", schema=None) as batch_op:
        batch_op.add_column(
            sa.Column("position", sa.Integer(), nullable=False, server_default="0")
        )

    conn = op.get_bind()
    righe = conn.execute(
        sa.text(
            "SELECT id, user_id FROM user_categories "
            "ORDER BY user_id, created_at, id"
        )
    ).fetchall()
    utente, posizione = None, 0
    for id_, user_id in righe:
        if user_id != utente:
            utente, posizione = user_id, 0
        conn.execute(
            sa.text("UPDATE user_categories SET position = :p WHERE id = :id"),
            {"p": posizione, "id": id_},
        )
        posizione += 1


def downgrade() -> None:
    with op.batch_alter_table("user_categories", schema=None) as batch_op:
        batch_op.drop_column("position")
