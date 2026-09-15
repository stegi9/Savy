"""
Il giorno di un movimento della banca è quello dell'operazione.

Le banche contabilizzano i pagamenti con carta anche settimane dopo, e il
giorno della spesa lo scrivono nella causale. Con il giorno di
contabilizzazione una spesa del 12 agosto compariva a metà settembre.
"""
from datetime import date

import pytest

import services.enable_banking as eb
from api.routes.bank_controller import impronte_precedenti
from models.account import Account
from models.transaction import Transaction
from services.import_service import PREFISSO_BANCA, ImportService, bank_fingerprint

CONTABILE = date(2026, 9, 15)


@pytest.mark.parametrize(
    "causale, attesa",
    [
        ("PAGAMENTO POS DEL 12/08/2026 ESSELUNGA", date(2026, 8, 12)),
        ("CARTA 12/08 ORE 13.45 BAR CENTRALE", date(2026, 8, 12)),
        ("OPERAZIONE 03.09.26 AMAZON", date(2026, 9, 3)),
        ("PAGAMENTO 15/09/2026", date(2026, 9, 15)),
        # La data di una fattura non è quella del pagamento.
        ("BONIFICO SALDO FATTURA DEL 20/08/2026", None),
        # Troppo lontana, o dopo la contabilizzazione: è un'altra cosa.
        ("RATA 12/05/2026", None),
        ("PRENOTAZIONE 20/09/2026", None),
        # Un importo non è una data.
        ("RICARICA 12.50 EUR", None),
        ("NESSUNA DATA", None),
    ],
)
def test_data_nella_causale(causale, attesa):
    assert eb.data_nella_causale(causale, CONTABILE) == attesa


def test_senza_anno_a_cavallo_dell_anno():
    assert eb.data_nella_causale("POS 28/12", date(2027, 1, 5)) == date(2026, 12, 28)


def test_prima_del_limite_resta_la_contabilizzazione():
    assert (
        eb.data_nella_causale("POS 30/07/2026", date(2026, 8, 2), date(2026, 8, 1))
        is None
    )


def test_la_data_dell_operazione_ha_la_precedenza():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "20.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-15",
        "transaction_date": "2026-09-10",
        "remittance_information": ["PAGAMENTO POS DEL 12/08/2026"],
    })
    assert riga.date == date(2026, 9, 10)
    assert riga.data_contabile == date(2026, 9, 15)


def test_senza_data_dell_operazione_si_legge_la_causale():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "20.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-15",
        "remittance_information": ["PAGAMENTO POS DEL 12/08/2026 ESSELUNGA"],
    })
    assert riga.date == date(2026, 8, 12)
    assert riga.data_contabile == date(2026, 9, 15)
    assert impronte_precedenti("conto", riga)


def test_senza_date_nella_causale_resta_la_contabilizzazione():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "20.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-15",
        "creditor": {"name": "ENEL"},
    })
    assert riga.date == date(2026, 9, 15)
    assert impronte_precedenti("conto", riga) == []


def _riga_e_vecchio_movimento(db, account_id, data_registrata):
    """Un movimento scaricato dalla versione precedente, e la stessa riga
    come la legge quella nuova."""
    conto = db.get(Account, account_id)
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "20.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-15",
        "entry_reference": "REF-1",
        "remittance_information": ["PAGAMENTO POS DEL 12/08/2026 ESSELUNGA"],
    })
    riga.impronta = bank_fingerprint(
        account_id, f"{riga.riferimento}|{riga.date.isoformat()}|{riga.amount:.2f}"
    )
    riga.impronte_precedenti = impronte_precedenti(account_id, riga)

    vecchio = Transaction(
        user_id=conto.user_id,
        account_id=account_id,
        merchant=riga.merchant,
        amount=20,
        transaction_type="expense",
        transaction_date=data_registrata,
        # Com'era calcolata prima: con il giorno di contabilizzazione.
        provider_transaction_id=bank_fingerprint(account_id, "REF-1|2026-09-15|-20.00"),
    )
    db.add(vecchio)
    db.commit()
    return conto.user_id, riga, vecchio.id


def _conto(test_client, auth_headers):
    return test_client.get("/api/v1/accounts", headers=auth_headers).json()["accounts"][0]["id"]


def test_un_movimento_gia_scaricato_cambia_data_invece_di_raddoppiare(
    test_client, auth_headers, db_session
):
    conto = _conto(test_client, auth_headers)
    utente, riga, vecchio = _riga_e_vecchio_movimento(db_session, conto, CONTABILE)

    esito = ImportService(db_session).import_rows(
        utente, conto, [riga], prefisso=PREFISSO_BANCA
    )

    assert esito["imported"] == 0
    assert esito["redated"] == 1
    db_session.expire_all()
    movimenti = db_session.query(Transaction).filter(Transaction.account_id == conto).all()
    assert [m.id for m in movimenti] == [vecchio]
    assert movimenti[0].transaction_date == date(2026, 8, 12)

    # Alla lettura dopo non cambia più niente.
    esito = ImportService(db_session).import_rows(
        utente, conto, [riga], prefisso=PREFISSO_BANCA
    )
    assert esito["imported"] == 0
    assert esito["redated"] == 0


def test_una_data_cambiata_a_mano_resta(test_client, auth_headers, db_session):
    conto = _conto(test_client, auth_headers)
    scelta = date(2026, 9, 1)
    utente, riga, vecchio = _riga_e_vecchio_movimento(db_session, conto, scelta)

    esito = ImportService(db_session).import_rows(
        utente, conto, [riga], prefisso=PREFISSO_BANCA
    )

    assert esito["imported"] == 0
    db_session.expire_all()
    assert db_session.get(Transaction, vecchio).transaction_date == scelta
