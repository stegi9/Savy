"""data dell'operazione dalla causale

I movimenti della banca prendevano il giorno di contabilizzazione. Per i
pagamenti con carta può arrivare settimane dopo la spesa, e il giorno vero
sta solo nella causale («PAGAMENTO POS DEL 12/08/2026»): una spesa di agosto
risultava di settembre. Da ora la sincronizzazione usa il giorno
dell'operazione; qui si correggono i movimenti già scaricati.

Le regole per leggere la data sono copiate da services/enable_banking.py e
non importate: una migrazione deve fare sempre la stessa cosa, anche se un
domani quel codice cambia.

Revision ID: c9e4b6d8f0a1
Revises: a3c5e7f9b1d2
"""
import re
from datetime import date, timedelta
from typing import Optional, Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "c9e4b6d8f0a1"
down_revision: Union[str, Sequence[str], None] = "a3c5e7f9b1d2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

DAL = date(2026, 8, 1)
MAX_RITARDO_GIORNI = 62
DATA_NEL_TESTO = re.compile(
    r"(?<![\d/.\-])(\d{1,2})[/.\-](\d{1,2})(?:[/.\-](\d{4}|\d{2}))?(?![\d/\-]|[.,]\d)"
)
DATA_DI_ALTRO = re.compile(r"FATT|\bFT\b|SCAD|\bRIF|\bORE\b", re.IGNORECASE)


def data_nella_causale(testo: Optional[str], contabile: date) -> Optional[date]:
    if not testo:
        return None
    for trovata in DATA_NEL_TESTO.finditer(testo):
        if DATA_DI_ALTRO.search(testo[max(0, trovata.start() - 15):trovata.start()]):
            continue
        giorno, mese, anno_scritto = trovata.groups()
        anno = contabile.year
        if anno_scritto:
            anno = int(anno_scritto) + (2000 if len(anno_scritto) == 2 else 0)
        try:
            candidata = date(anno, int(mese), int(giorno))
            if not anno_scritto and candidata > contabile:
                candidata = date(anno - 1, int(mese), int(giorno))
        except ValueError:
            continue
        if not contabile - timedelta(days=MAX_RITARDO_GIORNI) <= candidata <= contabile:
            continue
        if candidata < DAL:
            continue
        return candidata
    return None


def upgrade() -> None:
    conn = op.get_bind()
    righe = conn.execute(
        sa.text(
            "SELECT id, transaction_date, merchant, description FROM transactions "
            "WHERE provider_transaction_id LIKE 'bank:%'"
        )
    ).fetchall()

    aggiorna = sa.text(
        "UPDATE transactions SET transaction_date = :giorno WHERE id = :id"
    ).bindparams(sa.bindparam("giorno", type_=sa.Date))

    for id_, giorno, esercente, descrizione in righe:
        # SQLite restituisce le date come testo.
        contabile = giorno if isinstance(giorno, date) else date.fromisoformat(str(giorno)[:10])
        # La causale è nella descrizione quando la banca dà anche la
        # controparte, altrimenti è il nome stesso.
        vera = data_nella_causale(descrizione or esercente, contabile)
        if vera is not None and vera != contabile:
            conn.execute(aggiorna, {"giorno": vera, "id": id_})


def downgrade() -> None:
    # Il giorno di contabilizzazione non è conservato: non si torna indietro.
    pass
