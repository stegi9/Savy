"""
Import di movimenti da un estratto conto o dalla banca.

L'app legge il file, o la banca manda i movimenti, e tutto arriva qui come
righe con data, importo ed esercente: qui si decide cosa entra davvero.
Rileggere lo stesso periodo non deve raddoppiare i movimenti, e ogni riga
passa dalle regole di categorizzazione dell'utente, così quello che è già
noto arriva già a posto.
"""
import hashlib
import re
from collections import Counter
from datetime import date, timedelta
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

# Di quanti giorni può scostarsi la data della banca da quella scritta a
# mano per lo stesso movimento. Quando la banca non dà il giorno
# dell'operazione resta quello di contabilizzazione, che per un pagamento
# con carta fatto il venerdì può arrivare il martedì.
FINESTRA_GIORNI = 5

# I movimenti salvati di questi primi giorni di una rilettura non si usano
# per capire se la banca ha cambiato un codice: la banca può decidere cosa
# mandare in base al giorno di contabilizzazione, e uno di quei movimenti
# potrebbe mancare senza essere cambiato.
MARGINE_RILETTURA = 3

# Parole che compaiono nelle causali di qualunque movimento e non dicono
# niente su chi è l'esercente: senza toglierle, «Pagamento affitto»
# scritto a mano somiglierebbe a ogni «PAGAMENTO POS» della banca.
_PAROLE_VUOTE = frozenset({
    "pagamento", "pagam", "pos", "carta", "addebito", "accredito", "bonifico",
    "sepa", "sdd", "sct", "favore", "vostro", "disposizione", "operazione",
    "acquisto", "presso", "del", "della", "dei", "delle", "per", "con", "spa",
    "srl", "snc", "sas", "the", "and", "euro", "eur", "data", "ora",
})


def _parole(testo: Optional[str]) -> set:
    """Le parole che distinguono un esercente: minuscole, senza numeri."""
    return {
        p
        for p in re.split(r"[^0-9a-zà-ÿ]+", (testo or "").lower())
        if len(p) >= 3 and not p.isdigit() and p not in _PAROLE_VUOTE
    }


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


def _extra(extra: Optional[dict], riga) -> Optional[dict]:
    """I dati in più di un movimento nuovo, con quelli grezzi della banca."""
    dati = dict(extra) if extra else {}
    grezzi = getattr(riga, "dati_banca", None)
    if grezzi:
        dati["dati_banca"] = grezzi
    return dati or None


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
        riletti_dal: Optional[date] = None,
    ) -> dict:
        """
        Inserisce le righe che non esistono già. Restituisce quante sono
        entrate, quante erano doppie e quante restano da categorizzare.

        Una riga può portare la propria `impronta` (i movimenti della banca
        che hanno un codice); le altre la ricevono dal contenuto.

        `riletti_dal` dice che le righe sono tutti i movimenti che la banca
        ha su questo conto da quel giorno: serve a riconoscere quelli già
        salvati a cui la banca ha cambiato codice.
        """
        categorie = {c.id: c for c in self.categories.get_user_categories(user_id)}
        rows = list(rows)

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

        ricodificati = 0
        if riletti_dal is not None:
            ricodificati = self._codici_cambiati(user_id, account_id, rows, righe, riletti_dal)

        # Due caffè da un euro nello stesso bar lo stesso giorno sono due
        # movimenti veri, non un doppione: dal file si conta quante copie
        # esistono, e si accetta di arrivare a quel numero.
        copie = Counter(impronta for _, _, _, impronta in righe)

        imported = skipped = needs_review = redated = riconosciuti = 0
        inserite: Counter = Counter()
        nuovi: list[Transaction] = []
        modificati = ricodificati > 0
        # Quelli scritti a mano già abbinati a una riga di questo giro: due
        # righe uguali non devono prendersi lo stesso movimento.
        adottati: set = set()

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

            manuale = self._scritto_a_mano(user_id, account_id, r, importo, esercente, adottati)
            if manuale is not None:
                # Il movimento c'era già, scritto a mano: la banca lo
                # conferma invece di aggiungerne un secondo. Da ora lo si
                # riconosce dall'impronta; nome, data e categoria restano
                # quelli che l'utente ha scelto.
                adottati.add(manuale.id)
                manuale.provider_transaction_id = impronta
                manuale.extra_data = {**(manuale.extra_data or {}), "scritto_a_mano": True}
                riconosciuti += 1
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
                extra_data=_extra(extra, r),
            ))
            imported += 1

        if prefisso == PREFISSO_BANCA and self._completa_descrizioni(user_id, righe):
            modificati = True

        if nuovi or modificati:
            self.db.add_all(nuovi)
            self.db.commit()

        esito = {
            "imported": imported,
            "skipped_duplicates": skipped,
            "needs_review": needs_review,
            # Righe con una data precedente a quella da cui Savy tiene i
            # movimenti: l'estratto conto di un anno intero ne ha molte.
            "skipped_before_start": troppo_vecchi,
            # Movimenti già presenti con il giorno di contabilizzazione,
            # spostati al giorno dell'operazione.
            "redated": redated,
            # Movimenti scritti a mano che la banca o il file hanno
            # confermato: prima entravano una seconda volta.
            "matched_manual": riconosciuti,
        }
        if riletti_dal is not None:
            # Movimenti già salvati che la banca ha rimandato con un codice
            # diverso: contati anche fra i doppi, perché non sono entrati.
            esito["recoded"] = ricodificati
        return esito

    def _codici_cambiati(self, user_id, account_id, rows, righe, dal: date) -> int:
        """
        Riconosce i movimenti già salvati a cui la banca ha cambiato codice.

        Quando la banca non numera i movimenti, Enable Banking crea il codice
        dal giorno di contabilizzazione e dalla posizione nella giornata. Se
        la banca poi corregge quel giorno o riordina la giornata, il codice
        cambia: il movimento torna con un'impronta mai vista ed entrerebbe
        una seconda volta.

        Il segno che è successo: un movimento della banca salvato su questo
        conto da `dal` in poi non è più fra quelli che la banca ha mandato,
        e nello stesso giro ne arriva uno nuovo con lo stesso importo, lo
        stesso verso, una data vicina e lo stesso nome (o almeno una parola
        in comune). Allora sono lo stesso movimento: il vecchio prende la
        nuova impronta e il nuovo si riconosce come doppio.

        Restano fuori i trasferimenti: un'entrata trasformata in giroconto
        può portare l'impronta della banca di un altro conto, e qui non si
        saprebbe distinguerla.
        """
        if not righe:
            return 0
        presenti = {impronta for _, _, _, impronta in righe}
        for r in rows:
            presenti.update(getattr(r, "impronte_precedenti", None) or [])
            if getattr(r, "impronta", None):
                presenti.add(r.impronta)

        # Alcune banche danno meno giorni di quelli chiesti: conta solo il
        # tratto che hanno coperto davvero, che comincia dal primo giorno di
        # contabilizzazione arrivato. Un movimento fatto da quel giorno in
        # poi è stato contabilizzato dopo, quindi la banca l'ha mandato.
        coperto_dal = min(getattr(r, "data_contabile", None) or r.date for r in rows)
        inizio = max(dal + timedelta(days=MARGINE_RILETTURA), coperto_dal)

        gia_salvate = {
            pid
            for (pid,) in self.db.query(Transaction.provider_transaction_id).filter(
                Transaction.user_id == user_id,
                Transaction.provider_transaction_id.in_(presenti),
            )
        }
        sconosciute = [
            (r, importo, esercente, impronta)
            for r, importo, esercente, impronta in righe
            if impronta not in gia_salvate
            and not any(
                p in gia_salvate for p in (getattr(r, "impronte_precedenti", None) or [])
            )
        ]
        if not sconosciute:
            return 0

        orfani = [
            t
            for t in self.db.query(Transaction).filter(
                Transaction.user_id == user_id,
                Transaction.account_id == account_id,
                Transaction.provider_transaction_id.like(f"{PREFISSO_BANCA}:%"),
                Transaction.transaction_type.in_(("income", "expense")),
                Transaction.transaction_date >= inizio,
            )
            if t.provider_transaction_id not in presenti
        ]
        if not orfani:
            return 0

        presi: set = set()
        ricodificati = 0
        for r, importo, esercente, impronta in sconosciute:
            tipo = "income" if importo > 0 else "expense"
            parole = _parole(esercente) | _parole(getattr(r, "description", None))
            candidati = []
            for t in orfani:
                if t.id in presi or t.transaction_type != tipo:
                    continue
                if Decimal(str(t.amount)) != abs(importo):
                    continue
                distanza = abs((t.transaction_date - r.date).days)
                if distanza > FINESTRA_GIORNI:
                    continue
                stesso_nome = (t.merchant or "").strip().lower() == esercente.lower()
                if not stesso_nome and not (
                    (_parole(t.merchant) | _parole(t.description)) & parole
                ):
                    continue
                candidati.append((0 if stesso_nome else 1, distanza, str(t.created_at or ""), t))
            if not candidati:
                continue
            vecchio = min(candidati, key=lambda c: c[:3])[3]
            presi.add(vecchio.id)
            vecchio.provider_transaction_id = impronta
            ricodificati += 1

        if ricodificati:
            # Il conteggio dei doppi, subito dopo, deve già vederli.
            self.db.flush()
        return ricodificati

    def _completa_descrizioni(self, user_id: str, righe: list) -> bool:
        """
        Dà ai movimenti già salvati la descrizione completa della banca e
        i dati grezzi che la banca ha mandato.

        Prima la descrizione restava vuota quando il nome era la causale, e
        a un bonifico mancava il beneficiario («BONIFICO DISPOSTO A»). Si
        sostituisce una descrizione vuota, o una che è solo un pezzo del
        testo completo: quella la scrisse la banca. Una descrizione che
        l'utente ha cambiato non è un pezzo del testo della banca, e resta.
        """
        per_impronta = {impronta: r for r, _, _, impronta in righe}
        if not per_impronta:
            return False
        modificati = False
        for t in self.db.query(Transaction).filter(
            Transaction.user_id == user_id,
            Transaction.provider_transaction_id.in_(per_impronta.keys()),
        ):
            r = per_impronta[t.provider_transaction_id]

            grezzi = getattr(r, "dati_banca", None)
            if grezzi and (t.extra_data or {}).get("dati_banca") != grezzi:
                # Un dizionario nuovo: SQLAlchemy non vede le modifiche
                # fatte dentro quello che c'è.
                t.extra_data = {**(t.extra_data or {}), "dati_banca": grezzi}
                modificati = True

            completa = (getattr(r, "description", None) or "").strip()
            if not completa:
                continue
            attuale = " ".join((t.description or "").split())
            if attuale == completa:
                continue
            if attuale and attuale.lower() not in completa.lower():
                continue
            t.description = completa
            modificati = True
        return modificati

    def _scritto_a_mano(
        self, user_id, account_id, r, importo, esercente, adottati
    ) -> Optional[Transaction]:
        """
        Lo stesso movimento, se l'utente l'ha già scritto a mano.

        Era la causa principale dei saldi che non tornavano. L'utente segna
        «Esselunga, 62,40» il giorno della spesa; due giorni dopo la banca
        manda «PAGAMENTO POS ESSELUNGA 1234 MILANO» con la data di
        contabilizzazione. Nome e data diversi: il confronto per contenuto
        non li riconosceva, il movimento entrava due volte e il conto
        scendeva di 62,40 euro che nessuno aveva speso.

        Qui basta lo stesso importo, lo stesso verso e una data vicina. Fra
        più candidati vince chi ha una parola del nome in comune con la
        banca, poi il più vicino di data. Anche sbagliando candidato fra due
        dello stesso importo il saldo resta giusto, perché i due si
        equivalgono: cambia solo quale dei due porta l'impronta.
        """
        entrata = importo > 0
        q = self.db.query(Transaction).filter(
            Transaction.user_id == user_id,
            Transaction.provider_transaction_id.is_(None),
            Transaction.amount == abs(importo),
            Transaction.transaction_date >= r.date - timedelta(days=FINESTRA_GIORNI),
            Transaction.transaction_date <= r.date + timedelta(days=FINESTRA_GIORNI),
        )
        if entrata:
            # Un'entrata sul conto, o un trasferimento che ci arriva.
            q = q.filter(
                or_(
                    (Transaction.account_id == account_id)
                    & (Transaction.transaction_type == "income"),
                    (Transaction.transfer_account_id == account_id)
                    & (Transaction.transaction_type == "transfer"),
                )
            )
        else:
            # Una spesa dal conto, o un trasferimento che ne parte.
            q = q.filter(
                Transaction.account_id == account_id,
                or_(
                    Transaction.transaction_type.in_(("expense", "transfer")),
                    Transaction.transaction_type.is_(None),
                ),
            )

        candidati = [t for t in q.all() if t.id not in adottati]
        if not candidati:
            return None

        banca = _parole(esercente) | _parole(getattr(r, "description", None))

        def ordine(t: Transaction):
            in_comune = bool(_parole(t.merchant) & banca)
            return (
                0 if in_comune else 1,
                abs((t.transaction_date - r.date).days),
                str(t.created_at or ""),
            )

        return min(candidati, key=ordine)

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
        return len(self._importati(user_id, account_id))

    def delete_imported(self, user_id: str, account_id: Optional[str] = None) -> int:
        """
        Cancella i movimenti arrivati da un file o dalla banca, lasciando
        quelli scritti a mano.

        I conti collegati alla banca ripartono da capo: senza, la prossima
        sincronizzazione rileggerebbe solo l'ultima settimana e i movimenti
        appena cancellati non tornerebbero più.
        """
        righe = self._importati(user_id, account_id)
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

    def _importati(self, user_id: str, account_id: Optional[str]) -> list:
        """
        I movimenti arrivati da un file o dalla banca.

        Quelli scritti a mano e poi confermati dalla banca portano la sua
        impronta, ma sono dell'utente: cancellare «gli importati» non deve
        portarsi via il nome e la categoria che ha scelto. Restano, e alla
        prossima lettura la banca li riconosce dall'impronta.
        """
        return [
            t
            for t in self._query_imported(user_id, account_id).all()
            if not (t.extra_data or {}).get("scritto_a_mano")
        ]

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
