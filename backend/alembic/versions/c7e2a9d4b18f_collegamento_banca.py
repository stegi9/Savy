"""collegamento banca

Tabelle per leggere i movimenti dalla banca con Enable Banking:
autorizzazioni in corso, consensi e abbinamento dei conti.

Revision ID: c7e2a9d4b18f
Revises: b3d9e1c4a7f2
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "c7e2a9d4b18f"
down_revision: Union[str, Sequence[str], None] = "b3d9e1c4a7f2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.create_table(
        "bank_auth_requests",
        sa.Column("state", sa.String(length=64), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("aspsp_name", sa.String(length=100), nullable=False),
        sa.Column("aspsp_country", sa.String(length=2), nullable=False),
        sa.Column("code", sa.String(length=512), nullable=True),
        sa.Column("error", sa.String(length=255), nullable=True),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("state"),
    )
    op.create_index(
        op.f("ix_bank_auth_requests_user_id"), "bank_auth_requests", ["user_id"], unique=False
    )

    op.create_table(
        "bank_connections",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("session_id", sa.String(length=64), nullable=False),
        sa.Column("aspsp_name", sa.String(length=100), nullable=False),
        sa.Column("aspsp_country", sa.String(length=2), nullable=False),
        sa.Column("valid_until", sa.DateTime(), nullable=False),
        sa.Column("last_synced_at", sa.DateTime(), nullable=True),
        sa.Column("created_at", sa.DateTime(), nullable=False),
        sa.ForeignKeyConstraint(["user_id"], ["profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        op.f("ix_bank_connections_user_id"), "bank_connections", ["user_id"], unique=False
    )

    op.create_table(
        "bank_account_links",
        sa.Column("id", sa.String(length=36), nullable=False),
        sa.Column("connection_id", sa.String(length=36), nullable=False),
        sa.Column("user_id", sa.String(length=36), nullable=False),
        sa.Column("uid", sa.String(length=64), nullable=False),
        sa.Column("iban", sa.String(length=34), nullable=True),
        sa.Column("name", sa.String(length=140), nullable=True),
        sa.Column("currency", sa.String(length=3), nullable=True),
        sa.Column("identification_hash", sa.String(length=255), nullable=True),
        sa.Column("account_id", sa.String(length=36), nullable=True),
        sa.Column("last_synced_on", sa.Date(), nullable=True),
        sa.ForeignKeyConstraint(["account_id"], ["accounts.id"], ondelete="SET NULL"),
        sa.ForeignKeyConstraint(
            ["connection_id"], ["bank_connections.id"], ondelete="CASCADE"
        ),
        sa.ForeignKeyConstraint(["user_id"], ["profiles.id"], ondelete="CASCADE"),
        sa.PrimaryKeyConstraint("id"),
    )
    op.create_index(
        op.f("ix_bank_account_links_account_id"),
        "bank_account_links",
        ["account_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_bank_account_links_connection_id"),
        "bank_account_links",
        ["connection_id"],
        unique=False,
    )
    op.create_index(
        op.f("ix_bank_account_links_user_id"), "bank_account_links", ["user_id"], unique=False
    )


def downgrade() -> None:
    op.drop_index(op.f("ix_bank_account_links_user_id"), table_name="bank_account_links")
    op.drop_index(
        op.f("ix_bank_account_links_connection_id"), table_name="bank_account_links"
    )
    op.drop_index(op.f("ix_bank_account_links_account_id"), table_name="bank_account_links")
    op.drop_table("bank_account_links")
    op.drop_index(op.f("ix_bank_connections_user_id"), table_name="bank_connections")
    op.drop_table("bank_connections")
    op.drop_index(op.f("ix_bank_auth_requests_user_id"), table_name="bank_auth_requests")
    op.drop_table("bank_auth_requests")
