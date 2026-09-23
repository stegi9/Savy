"""nuovo utente con Google

`google_auth_requests.new_user` ricorda se l'accesso ha creato l'account:
l'app lo usa per aprire i primi passi a chi è appena arrivato.

Revision ID: b5e7a9c1d3f2
Revises: a8d2f4b6c1e3
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "b5e7a9c1d3f2"
down_revision: Union[str, Sequence[str], None] = "a8d2f4b6c1e3"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("google_auth_requests", schema=None) as batch_op:
        batch_op.add_column(
            sa.Column("new_user", sa.Boolean(), nullable=False, server_default=sa.false())
        )


def downgrade() -> None:
    with op.batch_alter_table("google_auth_requests", schema=None) as batch_op:
        batch_op.drop_column("new_user")
