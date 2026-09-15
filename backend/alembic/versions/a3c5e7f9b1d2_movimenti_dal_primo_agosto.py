"""movimenti dal primo agosto 2026

Savy tiene i movimenti dall'1 agosto 2026. Quelli precedenti, per lo più
scaricati dalla banca con i suoi 90 giorni, si cancellano; il loro effetto
passa nel saldo di partenza del conto, così nessun saldo cambia: il conto
riparte dall'1 agosto con i soldi che aveva quel giorno.

La data è scritta qui e non letta dalla configurazione: una migrazione deve
fare sempre la stessa cosa, anche se un domani quella data cambia.

Revision ID: a3c5e7f9b1d2
Revises: e1f3a5c7d9b2
"""
from collections import defaultdict
from datetime import date
from decimal import Decimal
from typing import Sequence, Union

import sqlalchemy as sa
from alembic import op

revision: str = "a3c5e7f9b1d2"
down_revision: Union[str, Sequence[str], None] = "e1f3a5c7d9b2"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None

DAL = date(2026, 8, 1)


def upgrade() -> None:
    conn = op.get_bind()

    # Il tipo Date fa convertire la data a SQLAlchemy: così il confronto
    # funziona allo stesso modo su Postgres e su SQLite, che le date le
    # conserva come testo.
    prima_del_limite = sa.bindparam("dal", DAL, type_=sa.Date)

    righe = conn.execute(
        sa.text(
            "SELECT account_id, transfer_account_id, transaction_type, amount "
            "FROM transactions WHERE transaction_date < :dal"
        ).bindparams(prima_del_limite)
    ).fetchall()
    if not righe:
        return

    # Stesse regole del calcolo dei saldi: un'entrata somma, tutto il resto
    # (spese, trasferimenti in uscita, righe senza tipo) sottrae, e il conto
    # che riceve un trasferimento somma.
    effetto = defaultdict(Decimal)
    for account_id, verso, tipo, importo in righe:
        importo = Decimal(str(importo or 0))
        if account_id:
            effetto[account_id] += importo if tipo == "income" else -importo
        if tipo == "transfer" and verso:
            effetto[verso] += importo

    for account_id, delta in effetto.items():
        if delta:
            # L'importo viaggia come testo e si converte nel database: SQLite
            # non accetta Decimal come parametro, e Postgres non somma un
            # numeric a un testo senza conversione esplicita.
            conn.execute(
                sa.text(
                    "UPDATE accounts SET initial_balance = "
                    "initial_balance + CAST(:delta AS NUMERIC(12, 2)) WHERE id = :id"
                ),
                {"delta": str(delta), "id": account_id},
            )

    conn.execute(
        sa.text("DELETE FROM transactions WHERE transaction_date < :dal").bindparams(
            prima_del_limite
        )
    )


def downgrade() -> None:
    # I movimenti cancellati non si possono ricostruire. I saldi di partenza
    # restano come sono: rimetterli com'erano senza i movimenti sposterebbe
    # tutti i saldi.
    pass
