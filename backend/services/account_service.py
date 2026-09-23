"""
Regole sui conti.
"""
from datetime import date, timedelta
from decimal import Decimal
from typing import List, Optional

import structlog
from sqlalchemy.orm import Session

from models.account import ACCOUNT_TYPES, Account
from repositories.account_repository import AccountRepository
from services.import_service import FINESTRA_GIORNI
from utils.exceptions import SavyException
from utils.ordine import riordina

logger = structlog.get_logger()

# Colori assegnati ai conti nuovi, presi in ordine dalla tavolozza delle
# categorie: sono già verificati come distinguibili fra loro, anche da chi
# non distingue rosso e verde.
COLORI = [
    "#176DA7",  # Blu
    "#068559",  # Smeraldo
    "#AA5F04",  # Bronzo
    "#8D0677",  # Prugna
    "#08B7C3",  # Ciano
    "#9E0102",  # Granata
    "#5556FD",  # Indaco
    "#8E9F0F",  # Oliva
]

ICONE_PER_TIPO = {
    "checking": "account_balance",
    "card": "credit_card",
    "cash": "payments",
    "savings": "savings",
    "investment": "trending_up",
    "other": "account_balance_wallet",
}


def _valore_di_mercato(tipo: str, valore: Optional[float]) -> dict:
    """Le colonne del valore di mercato, vuote se il conto non è un investimento."""
    if tipo != "investment" or valore is None:
        return {"market_value": None, "market_value_date": None}
    return {"market_value": Decimal(str(valore)), "market_value_date": date.today()}


class AccountNotFound(SavyException):
    def __init__(self, account_id: str):
        super().__init__(status_code=404, detail=f"Conto {account_id} non trovato")


class AccountInUse(SavyException):
    def __init__(self, movimenti: int):
        super().__init__(
            status_code=409,
            detail=(
                f"Questo conto ha {movimenti} movimenti. Archivialo invece di "
                f"eliminarlo, così lo storico e i report restano corretti."
            ),
        )


class LastAccount(SavyException):
    def __init__(self):
        super().__init__(
            status_code=409,
            detail="Deve restare almeno un conto attivo.",
        )


class InvalidTransfer(SavyException):
    def __init__(self, detail: str):
        super().__init__(status_code=400, detail=detail)


class AccountService:
    def __init__(self, db: Session):
        self.db = db
        self.repo = AccountRepository(db)

    def list_with_balances(self, user_id: str, include_archived: bool = False) -> List[dict]:
        """Conti dell'utente, ciascuno con il saldo calcolato."""
        conti = self.repo.list_for_user(user_id, include_archived=include_archived)
        saldi = self.repo.balances(user_id)
        return [self._dati(c, saldi) for c in conti]

    def describe(self, account: Account) -> dict:
        """Un conto solo, nella stessa forma dell'elenco."""
        return self._dati(account, self.repo.balances(account.user_id))

    def _dati(self, c: Account, saldi: dict) -> dict:
        contabile = saldi.get(c.id, Decimal("0"))
        return {
            "id": c.id,
            "name": c.name,
            "account_type": c.account_type,
            "initial_balance": float(c.initial_balance or 0),
            "current_balance": float(self._valore(c, contabile)),
            # Quello che dicono i movimenti. Per un investimento è quanto si
            # è versato; per un conto collegato alla banca, se non coincide
            # con il saldo, la differenza è un movimento doppio o mancante.
            "book_balance": float(contabile),
            "market_value": float(c.market_value) if c.market_value is not None else None,
            "market_value_date": (
                c.market_value_date.isoformat() if c.market_value_date else None
            ),
            # Il saldo dichiarato dalla banca all'ultima lettura, per i conti
            # collegati. Quando c'è, il saldo del conto parte da qui.
            "bank_balance": float(c.bank_balance) if c.bank_balance is not None else None,
            "bank_balance_at": (
                c.bank_balance_at.isoformat() if c.bank_balance_at else None
            ),
            "currency": c.currency,
            "color": c.color,
            "icon": c.icon,
            "position": c.position,
            "is_archived": c.is_archived,
            "transaction_count": self.repo.count_transactions(c.id),
        }

    def _valore(self, c: Account, contabile: Decimal) -> Decimal:
        """
        Quanto vale un conto oggi.

        Per un investimento con un valore di mercato è quel valore, più i
        movimenti dei giorni successivi: un versamento fatto dopo aver
        scritto il valore si vede subito, senza doverlo riaggiornare, e il
        patrimonio non cala spostando soldi dal conto corrente.

        Per un conto collegato alla banca è il saldo che la banca ha
        dichiarato, più le spese scritte a mano che la banca non ha ancora
        contabilizzato. Così coincide con l'app della banca a ogni
        aggiornamento, qualunque errore ci sia fra i movimenti di Savy; e
        una spesa segnata a mano si vede subito, senza aspettare la banca.

        «Non ancora contabilizzate» vuol dire recenti: dai giorni prima
        della lettura entro cui l'import sa ancora riconoscerle. Una spesa
        scritta a mano più vecchia di così, se la banca l'aveva, è già nel
        suo saldo; contarla di nuovo rifarebbe il raddoppio che si voleva
        togliere.

        In ogni altro caso è il saldo dei movimenti.
        """
        if c.account_type != "investment" and c.bank_balance is not None:
            valore = Decimal(str(c.bank_balance))
            if c.bank_balance_at:
                dal = c.bank_balance_at.date() - timedelta(days=FINESTRA_GIORNI)
                valore += self.repo.delta_manuali_dal(c.id, dal)
            return valore
        if c.account_type != "investment" or c.market_value is None:
            return contabile
        valore = Decimal(str(c.market_value))
        if c.market_value_date:
            valore += self.repo.delta_after(c.id, c.market_value_date)
        return valore

    def total_balance(self, user_id: str) -> Decimal:
        """
        Somma dei conti attivi.

        I conti archiviati restano fuori: rappresentano rapporti chiusi, e
        contarli gonfierebbe il patrimonio con soldi che non ci sono più.
        Gli investimenti contano per quanto valgono oggi, non per quanto ci
        si è versato.
        """
        saldi = self.repo.balances(user_id)
        return sum(
            (
                self._valore(c, saldi.get(c.id, Decimal("0")))
                for c in self.repo.list_for_user(user_id)
            ),
            Decimal("0"),
        )

    def create(
        self,
        user_id: str,
        name: str,
        account_type: str = "checking",
        initial_balance: float = 0.0,
        currency: str = "EUR",
        color: Optional[str] = None,
        icon: Optional[str] = None,
        market_value: Optional[float] = None,
    ) -> Account:
        if account_type not in ACCOUNT_TYPES:
            raise SavyException(
                status_code=400,
                detail=f"Tipo di conto non valido. Ammessi: {', '.join(ACCOUNT_TYPES)}",
            )

        esistenti = self.repo.list_for_user(user_id, include_archived=True)
        return self.repo.create(
            user_id=user_id,
            name=name.strip(),
            account_type=account_type,
            initial_balance=Decimal(str(initial_balance)),
            currency=currency,
            # Si assegna il primo colore non ancora usato, così due conti
            # nuovi non escono identici.
            color=color or self._colore_libero(esistenti),
            icon=icon or ICONE_PER_TIPO.get(account_type, "account_balance_wallet"),
            position=self.repo.next_position(user_id),
            **_valore_di_mercato(account_type, market_value),
        )

    def _colore_libero(self, esistenti: List[Account]) -> str:
        usati = {c.color for c in esistenti if c.color}
        for colore in COLORI:
            if colore not in usati:
                return colore
        return COLORI[len(esistenti) % len(COLORI)]

    def update(self, account_id: str, user_id: str, **campi) -> Account:
        account = self.repo.get(account_id, user_id)
        if not account:
            raise AccountNotFound(account_id)

        tipo = campi.get("account_type")
        if tipo is not None and tipo not in ACCOUNT_TYPES:
            raise SavyException(
                status_code=400,
                detail=f"Tipo di conto non valido. Ammessi: {', '.join(ACCOUNT_TYPES)}",
            )

        if campi.get("initial_balance") is not None:
            campi["initial_balance"] = Decimal(str(campi["initial_balance"]))
        if campi.get("name"):
            campi["name"] = campi["name"].strip()

        # Scritto direttamente e non passato al repository, che ignora i
        # valori nulli: qui un valore nullo vuol dire «togli il valore».
        tipo_finale = tipo or account.account_type
        if "market_value" in campi:
            valore = _valore_di_mercato(tipo_finale, campi.pop("market_value"))
            account.market_value = valore.get("market_value")
            account.market_value_date = valore.get("market_value_date")
        elif tipo_finale != "investment":
            # Un conto che smette di essere un investimento torna a valere
            # quanto dicono i movimenti.
            account.market_value = None
            account.market_value_date = None

        return self.repo.update(account, **campi)

    def archive(self, account_id: str, user_id: str, archiviato: bool = True) -> Account:
        account = self.repo.get(account_id, user_id)
        if not account:
            raise AccountNotFound(account_id)

        if archiviato:
            attivi = [c for c in self.repo.list_for_user(user_id) if c.id != account_id]
            if not attivi:
                raise LastAccount()

        account.is_archived = archiviato
        self.db.commit()
        self.db.refresh(account)
        return account

    def reorder(self, user_id: str, ids: List[str]) -> None:
        """Mette i conti nell'ordine scelto dall'utente."""
        riordina(self.repo.list_for_user(user_id, include_archived=True), ids)
        self.db.commit()

    def delete(self, account_id: str, user_id: str) -> None:
        """
        Elimina un conto, ma solo se non ha movimenti.

        Con dei movimenti l'eliminazione li lascerebbe senza conto e
        falserebbe ogni report passato: in quel caso si archivia.
        """
        account = self.repo.get(account_id, user_id)
        if not account:
            raise AccountNotFound(account_id)

        movimenti = self.repo.count_transactions(account_id)
        if movimenti > 0:
            raise AccountInUse(movimenti)

        attivi = [c for c in self.repo.list_for_user(user_id) if c.id != account_id]
        if not attivi:
            raise LastAccount()

        self.repo.delete(account)

    # ------------------------------------------------------------------
    # Supporto ai trasferimenti
    # ------------------------------------------------------------------
    def validate_transfer(self, user_id: str, da: Optional[str], a: Optional[str]) -> None:
        """Controlla che un trasferimento sia sensato prima di registrarlo."""
        if not da or not a:
            raise InvalidTransfer(
                "Un trasferimento richiede sia il conto di partenza sia quello di destinazione."
            )
        if da == a:
            raise InvalidTransfer("Il conto di partenza e quello di destinazione coincidono.")
        for account_id in (da, a):
            if not self.repo.get(account_id, user_id):
                raise AccountNotFound(account_id)

    def ensure_default(self, user_id: str, currency: str = "EUR") -> Account:
        """
        Restituisce un conto su cui registrare, creandone uno se non ce ne sono.

        Serve a chi si registra adesso: senza questo, la prima transazione non
        avrebbe dove andare e l'utente si troverebbe davanti a un errore prima
        ancora di capire che esistono i conti.
        """
        conti = self.repo.list_for_user(user_id)
        if conti:
            return conti[0]
        logger.info("default_account_created", user_id=user_id)
        return self.create(
            user_id=user_id,
            name="Conto principale",
            account_type="checking",
            currency=currency,
        )
