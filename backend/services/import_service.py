"""
Import di movimenti da un estratto conto.

L'app legge il CSV e lo traduce in righe con data, importo ed esercente:
qui si decide cosa entra davvero. Un file reimportato non deve raddoppiare
i movimenti, e ogni riga passa dalle regole di categorizzazione
dell'utente, così quello che è già noto arriva già a posto.
"""
import hashlib
from collections import Counter
from datetime import date
from decimal import Decimal
from typing import Iterable, Optional

from sqlalchemy.orm import Session

from models.transaction import Transaction
from repositories.merchant_rule_repository import MerchantRuleRepository
from repositories.category_repository import CategoryRepository


def fingerprint(account_id: str, giorno: date, importo: Decimal, esercente: str) -> str:
    """Impronta di una riga: stessa data, importo ed esercente sullo stesso
    conto sono lo stesso movimento, da qualunque file arrivino."""
    base = f"{account_id}|{giorno.isoformat()}|{abs(importo):.2f}|{esercente.strip().lower()}"
    return "csv:" + hashlib.sha1(base.encode("utf-8")).hexdigest()


class ImportService:
    def __init__(self, db: Session):
        self.db = db
        self.rules = MerchantRuleRepository(db)
        self.categories = CategoryRepository(db)

    def import_rows(self, user_id: str, account_id: str, rows: Iterable) -> dict:
        """
        Inserisce le righe che non esistono già. Restituisce quante sono
        entrate, quante erano doppie e quante restano da categorizzare.
        """
        categorie = {c.id: c for c in self.categories.get_user_categories(user_id)}

        righe = list(rows)

        # Due caffè da un euro nello stesso bar lo stesso giorno sono due
        # movimenti veri, non un doppione: dal file si conta quante copie
        # esistono, e si accetta di arrivare a quel numero.
        copie = Counter(
            fingerprint(
                account_id,
                r.date,
                Decimal(str(r.amount)),
                (r.merchant or "").strip() or "Movimento importato",
            )
            for r in righe
            if Decimal(str(r.amount)) != 0
        )

        imported = skipped = needs_review = 0
        inserite: Counter = Counter()
        nuovi: list[Transaction] = []

        for r in righe:
            importo = Decimal(str(r.amount))
            if importo == 0:
                continue
            esercente = (r.merchant or "").strip() or "Movimento importato"
            impronta = fingerprint(account_id, r.date, importo, esercente)

            if impronta not in inserite:
                inserite[impronta] = self._quanti_esistono(
                    user_id, account_id, r.date, importo, esercente, impronta
                )
            if inserite[impronta] >= copie[impronta]:
                skipped += 1
                continue
            inserite[impronta] += 1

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
            ))
            imported += 1

        if nuovi:
            self.db.add_all(nuovi)
            self.db.commit()

        return {
            "imported": imported,
            "skipped_duplicates": skipped,
            "needs_review": needs_review,
        }

    def count_imported(self, user_id: str, account_id: Optional[str] = None) -> int:
        """Quanti movimenti portano l'impronta di un import."""
        return self._query_imported(user_id, account_id).count()

    def delete_imported(self, user_id: str, account_id: Optional[str] = None) -> int:
        """Cancella i movimenti importati, lasciando quelli scritti a mano."""
        righe = self._query_imported(user_id, account_id).all()
        for riga in righe:
            self.db.delete(riga)
        self.db.commit()
        return len(righe)

    def _query_imported(self, user_id: str, account_id: Optional[str]):
        # L'impronta degli import comincia per "csv:", qualunque sia il
        # formato del file di partenza.
        q = self.db.query(Transaction).filter(
            Transaction.user_id == user_id,
            Transaction.provider_transaction_id.like("csv:%"),
        )
        if account_id:
            q = q.filter(Transaction.account_id == account_id)
        return q

    def _quanti_esistono(
        self, user_id, account_id, giorno, importo, esercente, impronta
    ) -> int:
        """
        Quanti movimenti identici a questo ci sono già.

        Per impronta si riconoscono i file già importati; per contenuto,
        i movimenti scritti a mano prima dell'import.
        """
        from sqlalchemy import func, or_

        return (
            self.db.query(Transaction.id)
            .filter(
                Transaction.user_id == user_id,
                Transaction.account_id == account_id,
                or_(
                    Transaction.provider_transaction_id == impronta,
                    (Transaction.transaction_date == giorno)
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
