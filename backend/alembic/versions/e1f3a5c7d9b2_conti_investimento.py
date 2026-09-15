"""conti investimento

Un conto d'investimento vale quanto dice il broker, non quanto si è
versato: si conserva il valore di mercato scritto dall'utente, con la data.

Revision ID: e1f3a5c7d9b2
Revises: d4a81f6c2e90
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "e1f3a5c7d9b2"
down_revision: Union[str, Sequence[str], None] = "d4a81f6c2e90"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("accounts", schema=None) as batch_op:
        batch_op.add_column(
            sa.Column("market_value", sa.Numeric(precision=12, scale=2), nullable=True)
        )
        batch_op.add_column(sa.Column("market_value_date", sa.Date(), nullable=True))


def downgrade() -> None:
    with op.batch_alter_table("accounts", schema=None) as batch_op:
        batch_op.drop_column("market_value_date")
        batch_op.drop_column("market_value")
