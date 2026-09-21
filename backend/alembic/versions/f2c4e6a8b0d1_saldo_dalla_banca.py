"""saldo dalla banca

Il saldo di un conto collegato segue quello dichiarato dalla banca:
`accounts.bank_balance` è l'ultimo saldo contabile letto e
`accounts.bank_balance_at` quando l'abbiamo letto. Sui movimenti scritti a
mano dopo quella lettura il saldo si muove subito, senza aspettare la banca.

`bank_account_links.use_balance` permette di spegnerlo per un conto solo,
quando la banca riporta un numero che non è il saldo — certe carte di
credito danno il debito col segno rovesciato.

Revision ID: f2c4e6a8b0d1
Revises: e5b7c1d3f8a4
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "f2c4e6a8b0d1"
down_revision: Union[str, Sequence[str], None] = "e5b7c1d3f8a4"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("accounts", schema=None) as batch_op:
        batch_op.add_column(sa.Column("bank_balance", sa.Numeric(12, 2), nullable=True))
        batch_op.add_column(sa.Column("bank_balance_at", sa.DateTime(), nullable=True))

    with op.batch_alter_table("bank_account_links", schema=None) as batch_op:
        batch_op.add_column(
            sa.Column(
                "use_balance",
                sa.Boolean(),
                nullable=False,
                server_default=sa.true(),
            )
        )


def downgrade() -> None:
    with op.batch_alter_table("bank_account_links", schema=None) as batch_op:
        batch_op.drop_column("use_balance")

    with op.batch_alter_table("accounts", schema=None) as batch_op:
        batch_op.drop_column("bank_balance_at")
        batch_op.drop_column("bank_balance")
