"""movimenti rivisti

`transactions.reviewed_at` è quando l'utente ha guardato un movimento e gli
andava bene così. I movimenti della banca e dei file nascono senza; quelli
scritti a mano lo hanno dalla creazione.

Per quelli che ci sono già: tutto ciò che è stato scritto a mano, o è
arrivato più di una settimana fa, si considera visto. Restano da vedere solo
gli ultimi arrivati, gli stessi che mostrava «Arrivati di recente»: segnare
da rivedere mesi di movimenti già controllati sarebbe solo rumore.

Revision ID: c9e1f3a5b7d2
Revises: b5e7a9c1d3f2
"""
from datetime import datetime, timedelta
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "c9e1f3a5b7d2"
down_revision: Union[str, Sequence[str], None] = "b5e7a9c1d3f2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("transactions", schema=None) as batch_op:
        batch_op.add_column(sa.Column("reviewed_at", sa.DateTime(), nullable=True))

    adesso = datetime.utcnow()
    op.get_bind().execute(
        sa.text(
            "UPDATE transactions SET reviewed_at = COALESCE(created_at, :adesso) "
            "WHERE provider_transaction_id IS NULL "
            "OR created_at IS NULL OR created_at < :limite"
        ),
        {"adesso": adesso, "limite": adesso - timedelta(days=7)},
    )


def downgrade() -> None:
    with op.batch_alter_table("transactions", schema=None) as batch_op:
        batch_op.drop_column("reviewed_at")
