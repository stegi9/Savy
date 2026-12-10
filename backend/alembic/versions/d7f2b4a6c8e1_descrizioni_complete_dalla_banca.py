"""descrizioni complete dalla banca

I movimenti della banca senza controparte prendevano la causale come nome e
restavano senza descrizione. Ora la descrizione porta sempre il testo
completo della banca, e la sincronizzazione la aggiunge ai movimenti già
salvati che non ne hanno una.

Per arrivare anche a quelli più vecchi dell'ultima settimana, i conti
collegati ripartono da capo: alla prossima sincronizzazione la banca rimanda
gli ultimi 90 giorni, i movimenti già presenti si riconoscono come doppi e
ricevono la descrizione. Non entra niente due volte.

Revision ID: d7f2b4a6c8e1
Revises: c9e1f3a5b7d2
"""
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "d7f2b4a6c8e1"
down_revision: Union[str, Sequence[str], None] = "c9e1f3a5b7d2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.get_bind().execute(sa.text("UPDATE bank_account_links SET last_synced_on = NULL"))


def downgrade() -> None:
    # Il giorno dell'ultima lettura non si recupera, e non serve: la
    # sincronizzazione successiva lo riscrive.
    pass
