"""sessioni per dispositivo

Aggiunge il nome del dispositivo ai refresh token, così l'utente può
riconoscere e chiudere una sessione sola invece di tutte.

Revision ID: b3d9e1c4a7f2
Revises: f09eec7301a2
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "b3d9e1c4a7f2"
down_revision: Union[str, Sequence[str], None] = "f09eec7301a2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("refresh_tokens", schema=None) as batch_op:
        batch_op.add_column(sa.Column("device_name", sa.String(length=100), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("refresh_tokens", schema=None) as batch_op:
        batch_op.drop_column("device_name")
