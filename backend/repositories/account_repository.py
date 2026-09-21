"""
Accesso ai conti e calcolo dei saldi.
"""
from datetime import date
from decimal import Decimal
from typing import Dict, List, Optional

from sqlalchemy import case, func, select
from sqlalchemy.orm import Session

from models.account import Account
from models.transaction import Transaction


class AccountRepository:
    def __init__(self, db: Session):
        self.db = db

    # ------------------------------------------------------------------
    # Lettura
    # ------------------------------------------------------------------
    def list_for_user(self, user_id: str, include_archived: bool = False) -> List[Account]:
        query = self.db.query(Account).filter(Account.user_id == user_id)
        if not include_archived:
            query = query.filter(Account.is_archived.is_(False))
        return query.order_by(Account.position, Account.created_at).all()

    def get(self, account_id: str, user_id: str) -> Optional[Account]:
        """
        Un conto, ma solo se appartiene a quell'utente.

        Il filtro sull'utente sta qui e non nei controller di proposito: è il
        punto in cui è impossibile dimenticarlo, e dimenticarlo significa
        lasciar leggere a qualcuno i conti di un altro.
        """
        return (
            self.db.query(Account)
            .filter(Account.id == account_id, Account.user_id == user_id)
            .first()
        )

    def count_transactions(self, account_id: str) -> int:
        """Quanti movimenti toccano questo conto, in entrata o in uscita."""
        return (
            self.db.query(func.count(Transaction.id))
            .filter(
                (Transaction.account_id == account_id)
                | (Transaction.transfer_account_id == account_id)
            )
            .scalar()
            or 0
        )

    # ------------------------------------------------------------------
    # Saldi
    # ------------------------------------------------------------------
    def balances(self, user_id: str) -> Dict[str, Decimal]:
        """
        Saldo corrente di ogni conto dell'utente, calcolato dai movimenti.

        Una query sola invece di una per conto: con pochi conti la differenza
        è trascurabile, ma la dashboard li chiede tutti insieme a ogni
        apertura e non ha senso moltiplicare i viaggi al database.

        Un trasferimento incide due volte, con segno opposto: esce dal conto
        di partenza ed entra in quello di destinazione.
        """
        uscite_ed_entrate = (
            select(
                Transaction.account_id.label("account_id"),
                func.sum(
                    case(
                        (Transaction.transaction_type == "income", Transaction.amount),
                        else_=-Transaction.amount,
                    )
                ).label("delta"),
            )
            .where(
                Transaction.user_id == user_id,
                Transaction.account_id.isnot(None),
            )
            .group_by(Transaction.account_id)
            .subquery()
        )

        # Il lato in entrata dei trasferimenti, che nella somma qui sopra
        # figura solo come uscita dal conto di partenza.
        trasferimenti_in_entrata = (
            select(
                Transaction.transfer_account_id.label("account_id"),
                func.sum(Transaction.amount).label("delta"),
            )
            .where(
                Transaction.user_id == user_id,
                Transaction.transaction_type == "transfer",
                Transaction.transfer_account_id.isnot(None),
            )
            .group_by(Transaction.transfer_account_id)
            .subquery()
        )

        saldi: Dict[str, Decimal] = {}
        for account in self.list_for_user(user_id, include_archived=True):
            saldi[account.id] = Decimal(str(account.initial_balance or 0))

        for riga in self.db.execute(select(uscite_ed_entrate)).all():
            if riga.account_id in saldi:
                saldi[riga.account_id] += Decimal(str(riga.delta or 0))

        for riga in self.db.execute(select(trasferimenti_in_entrata)).all():
            if riga.account_id in saldi:
                saldi[riga.account_id] += Decimal(str(riga.delta or 0))

        return saldi

    def delta_after(self, account_id: str, giorno: date) -> Decimal:
        """
        Di quanto hanno cambiato il conto i movimenti con data successiva a
        `giorno`, con le stesse regole dei saldi.
        """
        return self._effetto(
            account_id,
            self.db.query(
                Transaction.account_id,
                Transaction.transfer_account_id,
                Transaction.transaction_type,
                Transaction.amount,
            ).filter(
                (Transaction.account_id == account_id)
                | (Transaction.transfer_account_id == account_id),
                Transaction.transaction_date > giorno,
            ),
        )

    def delta_manuali_dal(self, account_id: str, giorno: date) -> Decimal:
        """
        Di quanto cambiano il conto i movimenti scritti a mano dal `giorno`
        in poi che la banca non ha ancora confermato.

        Sono le spese che l'utente ha già fatto e la banca non ha ancora
        contabilizzato: il suo saldo non le contiene, quello di Savy sì.
        Quando la banca le manda, l'import le riconosce e dà loro la sua
        impronta, e da lì escono da questa somma perché sono entrate nel
        saldo della banca.

        Si guarda la data del movimento e non il momento in cui è stato
        scritto: quel momento lo segna l'orologio del database, il saldo lo
        legge quello del server, e mettere a confronto due orologi diversi
        per stabilire cosa viene prima è una scommessa.
        """
        return self._effetto(
            account_id,
            self.db.query(
                Transaction.account_id,
                Transaction.transfer_account_id,
                Transaction.transaction_type,
                Transaction.amount,
            ).filter(
                (Transaction.account_id == account_id)
                | (Transaction.transfer_account_id == account_id),
                Transaction.provider_transaction_id.is_(None),
                Transaction.transaction_date >= giorno,
            ),
        )

    @staticmethod
    def _effetto(account_id: str, query) -> Decimal:
        righe = query.all()
        totale = Decimal("0")
        for da, verso, tipo, importo in righe:
            importo = Decimal(str(importo or 0))
            if da == account_id:
                totale += importo if tipo == "income" else -importo
            if tipo == "transfer" and verso == account_id:
                totale += importo
        return totale

    def balance(self, account_id: str, user_id: str) -> Decimal:
        return self.balances(user_id).get(account_id, Decimal("0"))

    # ------------------------------------------------------------------
    # Scrittura
    # ------------------------------------------------------------------
    def create(self, **campi) -> Account:
        account = Account(**campi)
        self.db.add(account)
        self.db.commit()
        self.db.refresh(account)
        return account

    def update(self, account: Account, **campi) -> Account:
        for chiave, valore in campi.items():
            if valore is not None:
                setattr(account, chiave, valore)
        self.db.commit()
        self.db.refresh(account)
        return account

    def delete(self, account: Account) -> None:
        self.db.delete(account)
        self.db.commit()

    def next_position(self, user_id: str) -> int:
        massimo = (
            self.db.query(func.max(Account.position))
            .filter(Account.user_id == user_id)
            .scalar()
        )
        return (massimo or 0) + 1
