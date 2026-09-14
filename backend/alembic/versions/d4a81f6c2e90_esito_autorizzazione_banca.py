"""esito autorizzazione banca

Ricorda quale collegamento ha prodotto un'autorizzazione, così chiederne
l'esito una seconda volta restituisce il collegamento invece di «scaduto».

Revision ID: d4a81f6c2e90
Revises: c7e2a9d4b18f
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "d4a81f6c2e90"
down_revision: Union[str, Sequence[str], None] = "c7e2a9d4b18f"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("bank_auth_requests", schema=None) as batch_op:
        batch_op.add_column(sa.Column("connection_id", sa.String(length=36), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("bank_auth_requests", schema=None) as batch_op:
        batch_op.drop_column("connection_id")
