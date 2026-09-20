"""
Import di movimenti da un estratto conto o dalla banca.

L'app legge il file, o la banca manda i movimenti, e tutto arriva qui come
righe con data, importo ed esercente: qui si decide cosa entra davvero.
Rileggere lo stesso periodo non deve raddoppiare i movimenti, e ogni riga
passa dalle regole di categorizzazione dell'utente, così quello che è già
noto arriva già a posto.
"""
import hashlib
from collections import Counter
from datetime import date
from decimal import Decimal
from typing import Iterable, Optional

from sqlalchemy import func, or_
from sqlalchemy.orm import Session

from config import settings
from models.bank import BankAccountLink
from models.transaction import Transaction
from repositories.merchant_rule_repository import MerchantRuleRepository
from repositories.category_repository import CategoryRepository

# Il prefisso dell'impronta dice da dove arriva un movimento: serve a
# mostrarlo all'utente e ad annullare gli import senza toccare quelli scritti
# a mano. I movimenti scaricati dalla banca prima che esistesse «bank:»
# portano «csv:» e risultano arrivati da un estratto conto.
PREFISSO_FILE = "csv"
PREFISSO_BANCA = "bank"


def fingerprint(
    account_id: str,
    giorno: date,
    importo: Decimal,
    esercente: str,
    prefisso: str = PREFISSO_FILE,
) -> str:
    """Impronta di una riga: stessa data, importo ed esercente sullo stesso
    conto sono lo stesso movimento, da qualunque file arrivino."""
    base = f"{account_id}|{giorno.isoformat()}|{abs(importo):.2f}|{esercente.strip().lower()}"
    # usedforsecurity=False: questa è una chiave di deduplica, non una firma.
    # Nessuno guadagna niente a costruire due movimenti con la stessa
    # impronta, e dirlo esplicitamente evita che gli analizzatori
    # segnalino SHA-1 come se qui proteggesse qualcosa.
    return f"{prefisso}:" + hashlib.sha1(
        base.encode("utf-8"), usedforsecurity=False
    ).hexdigest()


def bank_fingerprint(account_id: str, riferimento: str) -> str:
    """
    Impronta di un movimento che la banca identifica con un proprio codice.

    Più affidabile del contenuto: fra una lettura e l'altra la banca può
    cambiare la descrizione di un movimento, e con l'impronta sul testo
    diventerebbe un movimento nuovo.
    """
    base = f"{account_id}|{riferimento}"
    # Come sopra: impronta per riconoscere un duplicato, non per proteggere.
    return f"{PREFISSO_BANCA}:" + hashlib.sha1(
        base.encode("utf-8"), usedforsecurity=False
    ).hexdigest()


def origine_movimento(provider_transaction_id: Optional[str]) -> str:
    """«bank», «file» o «manual»: da dove arriva un movimento."""
    if not provider_transaction_id:
        return "manual"
    if provider_transaction_id.startswith(f"{PREFISSO_BANCA}:"):
        return "bank"
    return "file"


class ImportService:
    def __init__(self, db: Session):
        self.db = db
        self.rules = MerchantRuleRepository(db)
        self.categories = CategoryRepository(db)

    def import_rows(
        self,
        user_id: str,
        account_id: str,
        rows: Iterable,
        prefisso: str = PREFISSO_FILE,
        extra: Optional[dict] = None,
    ) -> dict:
        """
        Inserisce le righe che non esistono già. Restituisce quante sono
        entrate, quante erano doppie e quante restano da categorizzare.

        Una riga può portare la propria `impronta` (i movimenti della banca
        che hanno un codice); le altre la ricevono dal contenuto.
        """
        categorie = {c.id: c for c in self.categories.get_user_categories(user_id)}

        righe = []
        troppo_vecchi = 0
        for r in rows:
            importo = Decimal(str(r.amount))
            if importo == 0:
                continue
            if r.date < settings.movimenti_dal:
                troppo_vecchi += 1
                continue
            esercente = (r.merchant or "").strip() or "Movimento importato"
            impronta = getattr(r, "impronta", None) or fingerprint(
                account_id, r.date, importo, esercente, prefisso
            )
            righe.append((r, importo, esercente, impronta))

        # Due caffè da un euro nello stesso bar lo stesso giorno sono due
        # movimenti veri, non un doppione: dal file si conta quante copie
        # esistono, e si accetta di arrivare a quel numero.
        copie = Counter(impronta for _, _, _, impronta in righe)

        imported = skipped = needs_review = redated = 0
        inserite: Counter = Counter()
        nuovi: list[Transaction] = []
        modificati = False

        for r, importo, esercente, impronta in righe:
            if impronta not in inserite:
                inserite[impronta] = self._quanti_esistono(
                    user_id, account_id, r.date, importo, esercente, impronta
                )
            if inserite[impronta] >= copie[impronta]:
                skipped += 1
                continue
            inserite[impronta] += 1

            vecchio = self._versione_precedente(user_id, r)
            if vecchio is not None:
                # Da ora lo si riconosce dall'impronta nuova. La data si sposta
                # solo se è ancora quella di contabilizzazione: una data
                # scelta dall'utente resta.
                vecchio.provider_transaction_id = impronta
                if vecchio.transaction_date == getattr(r, "data_contabile", None):
                    vecchio.transaction_date = r.date
                    redated += 1
                else:
                    skipped += 1
                modificati = True
                continue

            tipo = "income" if importo > 0 else "expense"
            # La categoria decisa in fase di analisi ha la precedenza: è
            # quella che l'utente ha visto nell'anteprima.
            categoria = self._categoria_scelta(getattr(r, "category_id", None), tipo, categorie)
            if categoria is None:
                categoria = self._categoria_da_regola(user_id, esercente, tipo, categorie)
            da_rivedere = categoria is None
            if da_rivedere:
                needs_review += 1

            nuovi.append(Transaction(
                user_id=user_id,
                account_id=account_id,
                merchant=esercente,
                description=(r.description or "").strip() or None,
                amount=abs(importo),
                transaction_type=tipo,
                transaction_date=r.date,
                category_id=categoria.id if categoria else None,
                category=categoria.name if categoria else None,
                needs_review=da_rivedere,
                provider_transaction_id=impronta,
                extra_data=dict(extra) if extra else None,
            ))
            imported += 1

        if nuovi or modificati:
            self.db.add_all(nuovi)
            self.db.commit()

        return {
            "imported": imported,
            "skipped_duplicates": skipped,
            "needs_review": needs_review,
            # Righe con una data precedente a quella da cui Savy tiene i
            # movimenti: l'estratto conto di un anno intero ne ha molte.
            "skipped_before_start": troppo_vecchi,
            # Movimenti già presenti con il giorno di contabilizzazione,
            # spostati al giorno dell'operazione.
            "redated": redated,
        }

    def _versione_precedente(self, user_id: str, r) -> Optional[Transaction]:
        """
        Lo stesso movimento, scaricato quando la data era quella di
        contabilizzazione.

        L'impronta contiene la data: passando al giorno dell'operazione la
        stessa riga ne ha una diversa, e senza questo controllo entrerebbe
        una seconda volta.
        """
        precedenti = getattr(r, "impronte_precedenti", None)
        if not precedenti:
            return None
        return (
            self.db.query(Transaction)
            .filter(
                Transaction.user_id == user_id,
                Transaction.provider_transaction_id.in_(precedenti),
            )
            .order_by(Transaction.created_at)
            .first()
        )

    def count_imported(self, user_id: str, account_id: Optional[str] = None) -> int:
        """Quanti movimenti arrivano da un file o dalla banca."""
        return self._query_imported(user_id, account_id).count()

    def delete_imported(self, user_id: str, account_id: Optional[str] = None) -> int:
        """
        Cancella i movimenti arrivati da un file o dalla banca, lasciando
        quelli scritti a mano.

        I conti collegati alla banca ripartono da capo: senza, la prossima
        sincronizzazione rileggerebbe solo l'ultima settimana e i movimenti
        appena cancellati non tornerebbero più.
        """
        righe = self._query_imported(user_id, account_id).all()
        for riga in righe:
            self.db.delete(riga)

        collegamenti = self.db.query(BankAccountLink).filter(
            BankAccountLink.user_id == user_id
        )
        if account_id:
            collegamenti = collegamenti.filter(BankAccountLink.account_id == account_id)
        collegamenti.update(
            {BankAccountLink.last_synced_on: None}, synchronize_session=False
        )

        self.db.commit()
        return len(righe)

    def _query_imported(self, user_id: str, account_id: Optional[str]):
        q = self.db.query(Transaction).filter(
            Transaction.user_id == user_id,
            or_(
                Transaction.provider_transaction_id.like(f"{PREFISSO_FILE}:%"),
                Transaction.provider_transaction_id.like(f"{PREFISSO_BANCA}:%"),
            ),
        )
        if account_id:
            q = q.filter(Transaction.account_id == account_id)
        return q

    def _quanti_esistono(
        self, user_id, account_id, giorno, importo, esercente, impronta
    ) -> int:
        """
        Quanti movimenti identici a questo ci sono già.

        Per impronta si riconoscono i file già importati e i movimenti della
        banca già scaricati; per contenuto, i movimenti scritti a mano prima
        dell'import o arrivati da un'altra fonte con lo stesso esercente.
        """
        # L'impronta contiene già il conto, quindi la si cerca senza filtrare
        # per conto: un'entrata trasformata in trasferimento in arrivo passa
        # sul conto di partenza, e la banca non deve riscaricarla.
        return (
            self.db.query(Transaction.id)
            .filter(
                Transaction.user_id == user_id,
                or_(
                    Transaction.provider_transaction_id == impronta,
                    (Transaction.account_id == account_id)
                    & (Transaction.transaction_date == giorno)
                    & (Transaction.amount == abs(importo))
                    & (func.lower(Transaction.merchant) == esercente.lower()),
                ),
            )
            .count()
        )

    def _categoria_scelta(self, category_id, tipo, categorie) -> Optional[object]:
        """La categoria indicata dall'app, se esiste ed è del tipo giusto."""
        if not category_id:
            return None
        cat = categorie.get(category_id)
        if cat is None or (cat.category_type or "expense") != tipo:
            return None
        return cat

    def _categoria_da_regola(self, user_id, esercente, tipo, categorie) -> Optional[object]:
        regola = self.rules.find_rule(user_id, esercente)
        if not regola:
            return None
        cat = categorie.get(regola.category_id)
        # Una regola verso una categoria del tipo sbagliato (entrata su una
        # spesa) non si applica.
        if cat is None or (cat.category_type or "expense") != tipo:
            return None
        return cat
