"""
I dati dell'utente che il coach può leggere.

Due livelli. Il riepilogo entra in ogni conversazione: saldi, mese in corso,
bollette. Gli strumenti danno il dettaglio quando la domanda lo richiede,
e il modello li chiama da sé. Tutto è calcolato qui, dal database: il
modello non fa somme sui movimenti, legge risultati già corretti.
"""
from calendar import monthrange
from datetime import date, timedelta
from typing import Any, Callable, Dict, List, Optional, Tuple

from sqlalchemy import func, or_
from sqlalchemy.orm import Session

from models.transaction import Transaction
from models.category import UserCategory
from repositories.category_repository import CategoryRepository
from repositories.recurring_bill_repository import RecurringBillRepository
from services.account_service import AccountService

NOMI_TIPO_CONTO = {
    "checking": "conto corrente",
    "card": "carta",
    "cash": "contanti",
    "savings": "risparmio",
    "investment": "investimento",
    "other": "altro",
}

MESI = [
    "gennaio", "febbraio", "marzo", "aprile", "maggio", "giugno", "luglio",
    "agosto", "settembre", "ottobre", "novembre", "dicembre",
]

# Un tetto a quello che uno strumento restituisce: il modello non ha bisogno
# di cinquecento righe per rispondere, e ogni riga costa all'utente.
MAX_MOVIMENTI = 40

# Sotto questo margine una spesa non è mai del tutto tranquilla.
RISERVA_MINIMA = 300.0


def _euro(valore) -> float:
    return round(float(valore or 0), 2)


def _primo_del_mese(giorno: date) -> date:
    return giorno.replace(day=1)


def _mese_prima(giorno: date) -> date:
    return (_primo_del_mese(giorno) - timedelta(days=1)).replace(day=1)


def _ultimo_del_mese(giorno: date) -> date:
    return giorno.replace(day=monthrange(giorno.year, giorno.month)[1])


def _uscita():
    # I movimenti senza tipo sono di prima che il tipo esistesse: spese.
    return or_(Transaction.transaction_type == "expense", Transaction.transaction_type.is_(None))


def _totali(db: Session, user_id: str, dal: date, al: date) -> Tuple[float, float]:
    """Entrate e uscite di un periodo, trasferimenti esclusi."""
    base = db.query(func.coalesce(func.sum(Transaction.amount), 0)).filter(
        Transaction.user_id == user_id,
        Transaction.transaction_date >= dal,
        Transaction.transaction_date <= al,
    )
    entrate = base.filter(Transaction.transaction_type == "income").scalar()
    uscite = base.filter(_uscita()).scalar()
    return _euro(entrate), _euro(uscite)


def _per_categoria(db: Session, user_id: str, dal: date, al: date) -> List[Dict[str, Any]]:
    righe = (
        db.query(
            UserCategory.name,
            UserCategory.budget_monthly,
            func.sum(Transaction.amount),
            func.count(Transaction.id),
        )
        .outerjoin(UserCategory, Transaction.category_id == UserCategory.id)
        .filter(
            Transaction.user_id == user_id,
            Transaction.transaction_date >= dal,
            Transaction.transaction_date <= al,
            _uscita(),
        )
        .group_by(UserCategory.name, UserCategory.budget_monthly)
        .all()
    )
    risultato = [
        {
            "categoria": nome or "Senza categoria",
            "totale": _euro(totale),
            "movimenti": int(quanti),
            **({"budget_mensile": _euro(budget)} if budget else {}),
        }
        for nome, budget, totale, quanti in righe
    ]
    return sorted(risultato, key=lambda r: -r["totale"])


def _data(valore: Any, predefinita: date) -> date:
    try:
        return date.fromisoformat(str(valore)[:10]) if valore else predefinita
    except ValueError:
        return predefinita


def valuta(riepilogo: Dict[str, Any], prezzo: float) -> Dict[str, Any]:
    """Il calcolo di valuta_spesa, condiviso con la risposta senza AI."""
    r = riepilogo
    prevista = r["spesa_normale_prevista_fino_a_fine_mese"]
    margine = round(r["disponibile_dopo_le_bollette"] - prezzo - prevista, 2)
    # La riserva per gli imprevisti: una mensilità di uscite, e comunque non
    # meno di RISERVA_MINIMA, che conta per chi non ha ancora storico.
    mensilita = max(
        r["media_uscite_ultimi_3_mesi"]
        or r["mese_scorso"]["uscite"]
        or r["mese_in_corso"]["uscite"],
        RISERVA_MINIMA,
    )
    if margine <= 0:
        verdetto = "non sostenibile"
    elif margine < mensilita:
        verdetto = "attenzione"
    else:
        verdetto = "sostenibile"
    return {
        "prezzo": prezzo,
        "disponibile_dopo_le_bollette": r["disponibile_dopo_le_bollette"],
        "spesa_normale_prevista_fino_a_fine_mese": prevista,
        "margine_dopo_la_spesa": margine,
        "una_mensilita_di_uscite": round(mensilita, 2),
        "verdetto": verdetto,
    }


class DatiCoach:
    """Legge i dati di un utente, per una conversazione."""

    def __init__(self, db: Session, user_id: str, oggi: Optional[date] = None):
        self.db = db
        self.user_id = user_id
        self.oggi = oggi or date.today()
        self._riepilogo: Optional[Dict[str, Any]] = None

    # ------------------------------------------------------------------
    # Riepilogo
    # ------------------------------------------------------------------

    def conti(self) -> List[Dict[str, Any]]:
        return [
            {
                "nome": c["name"],
                "tipo": NOMI_TIPO_CONTO.get(c["account_type"], c["account_type"]),
                "saldo": _euro(c["current_balance"]),
            }
            for c in AccountService(self.db).list_with_balances(self.user_id)
        ]

    def bollette(self) -> List[Dict[str, Any]]:
        return [
            {
                "nome": b.name,
                "importo": _euro(b.amount),
                "giorno_del_mese": b.due_day,
                "fornitore": b.provider,
            }
            for b in RecurringBillRepository(self.db).get_active_bills(self.user_id)
        ]

    def riepilogo(self) -> Dict[str, Any]:
        """La situazione di oggi, in numeri già calcolati."""
        if self._riepilogo is None:
            self._riepilogo = self._calcola_riepilogo()
        return self._riepilogo

    def _calcola_riepilogo(self) -> Dict[str, Any]:
        oggi = self.oggi
        conti = self.conti()
        liquidi = sum(c["saldo"] for c in conti if c["tipo"] != "investimento")
        investiti = sum(c["saldo"] for c in conti if c["tipo"] == "investimento")

        inizio_mese = _primo_del_mese(oggi)
        entrate, uscite = _totali(self.db, self.user_id, inizio_mese, oggi)
        precedente = _mese_prima(oggi)
        entrate_prec, uscite_prec = _totali(
            self.db, self.user_id, precedente, _ultimo_del_mese(precedente)
        )

        # Media delle uscite degli ultimi tre mesi interi: il metro con cui
        # giudicare se il mese in corso è nella norma.
        mese = precedente
        uscite_mesi = []
        for _ in range(3):
            uscite_mesi.append(_totali(self.db, self.user_id, mese, _ultimo_del_mese(mese))[1])
            mese = _mese_prima(mese)
        con_dati = [u for u in uscite_mesi if u > 0]
        media = round(sum(con_dati) / len(con_dati), 2) if con_dati else None

        # Quanto spenderà ancora di solito da qui a fine mese, bollette a
        # parte: dalla media dei mesi passati o, senza storico, dal ritmo del
        # mese in corso. Serve a valutare una spesa senza dimenticare la
        # vita normale che resta da pagare.
        giorni_rimasti = (_ultimo_del_mese(oggi) - oggi).days
        al_giorno = (media / 30) if media else (uscite / max(oggi.day, 1))
        spesa_prevista = round(al_giorno * giorni_rimasti, 2)

        bollette = self.bollette()
        in_arrivo = [
            b for b in bollette if b["giorno_del_mese"] and b["giorno_del_mese"] > oggi.day
        ]
        da_pagare = round(sum(b["importo"] for b in in_arrivo), 2)

        da_categorizzare = (
            self.db.query(func.count(Transaction.id))
            .filter(
                Transaction.user_id == self.user_id,
                Transaction.category_id.is_(None),
                or_(
                    Transaction.transaction_type.is_(None),
                    Transaction.transaction_type != "transfer",
                ),
            )
            .scalar()
        )

        return {
            "oggi": oggi.isoformat(),
            "giorni_alla_fine_del_mese": giorni_rimasti,
            "conti": conti,
            "liquidita_totale": round(liquidi, 2),
            "investimenti_totale": round(investiti, 2),
            "mese_in_corso": {
                "mese": f"{MESI[oggi.month - 1]} {oggi.year}",
                "entrate": entrate,
                "uscite": uscite,
                "uscite_per_categoria": _per_categoria(
                    self.db, self.user_id, inizio_mese, oggi
                )[:8],
            },
            "mese_scorso": {
                "mese": f"{MESI[precedente.month - 1]} {precedente.year}",
                "entrate": entrate_prec,
                "uscite": uscite_prec,
            },
            "media_uscite_ultimi_3_mesi": media,
            "bollette_ricorrenti": bollette,
            "bollette_ancora_da_pagare_questo_mese": da_pagare,
            "disponibile_dopo_le_bollette": round(liquidi - da_pagare, 2),
            "spesa_normale_prevista_fino_a_fine_mese": spesa_prevista,
            "movimenti_senza_categoria": int(da_categorizzare or 0),
            "categorie": [
                c.name
                for c in CategoryRepository(self.db).get_user_categories(self.user_id)
            ],
        }

    # ------------------------------------------------------------------
    # Strumenti
    # ------------------------------------------------------------------

    def spese_per_categoria(self, dal=None, al=None, **_) -> Dict[str, Any]:
        inizio = _data(dal, _primo_del_mese(self.oggi))
        fine = _data(al, self.oggi)
        categorie = _per_categoria(self.db, self.user_id, inizio, fine)
        return {
            "dal": inizio.isoformat(),
            "al": fine.isoformat(),
            "totale_uscite": round(sum(c["totale"] for c in categorie), 2),
            "categorie": categorie,
        }

    def cerca_movimenti(
        self, testo=None, categoria=None, tipo=None, dal=None, al=None, limite=None, **_
    ) -> Dict[str, Any]:
        inizio = _data(dal, self.oggi - timedelta(days=90))
        fine = _data(al, self.oggi)
        query = (
            self.db.query(Transaction, UserCategory.name)
            .outerjoin(UserCategory, Transaction.category_id == UserCategory.id)
            .filter(
                Transaction.user_id == self.user_id,
                Transaction.transaction_date >= inizio,
                Transaction.transaction_date <= fine,
            )
        )
        if testo:
            # Più alternative insieme: «netflix, spotify, disney».
            parole = [p.strip().lower() for p in str(testo).replace("|", ",").split(",")]
            query = query.filter(
                or_(
                    *(
                        colonna.like(f"%{parola}%")
                        for parola in parole
                        if parola
                        for colonna in (
                            func.lower(Transaction.merchant),
                            func.lower(Transaction.description),
                        )
                    )
                )
            )
        if categoria:
            if str(categoria).lower() in ("senza categoria", "nessuna", "none"):
                query = query.filter(Transaction.category_id.is_(None))
            else:
                query = query.filter(
                    func.lower(UserCategory.name).like(f"%{str(categoria).lower()}%")
                )
        if tipo in ("expense", "uscita", "uscite"):
            query = query.filter(_uscita())
        elif tipo in ("income", "entrata", "entrate"):
            query = query.filter(Transaction.transaction_type == "income")

        righe = query.order_by(Transaction.transaction_date.desc()).all()
        try:
            quanti = max(1, min(int(limite or 20), MAX_MOVIMENTI))
        except (TypeError, ValueError):
            quanti = 20

        uscite = sum(t.amount for t, _ in righe if t.transaction_type in ("expense", None))
        entrate = sum(t.amount for t, _ in righe if t.transaction_type == "income")
        return {
            "dal": inizio.isoformat(),
            "al": fine.isoformat(),
            "trovati": len(righe),
            "totale_uscite": _euro(uscite),
            "totale_entrate": _euro(entrate),
            "movimenti": [
                {
                    "data": t.transaction_date.isoformat(),
                    "nome": (t.merchant or "")[:80],
                    "importo": _euro(t.amount),
                    "tipo": {"income": "entrata", "transfer": "trasferimento"}.get(
                        t.transaction_type, "uscita"
                    ),
                    "categoria": nome_categoria or "Senza categoria",
                }
                for t, nome_categoria in righe[:quanti]
            ],
            **({"nota": f"Mostrati i {quanti} più recenti."} if len(righe) > quanti else {}),
        }

    def andamento_mensile(self, mesi=None, categoria=None, **_) -> Dict[str, Any]:
        try:
            quanti = max(1, min(int(mesi or 6), 24))
        except (TypeError, ValueError):
            quanti = 6
        risultato = []
        mese = _primo_del_mese(self.oggi)
        for _ in range(quanti):
            fine = min(_ultimo_del_mese(mese), self.oggi)
            voce: Dict[str, Any] = {"mese": f"{MESI[mese.month - 1]} {mese.year}"}
            if categoria:
                cerca = str(categoria).lower()
                voce["uscite_categoria"] = round(
                    sum(
                        c["totale"]
                        for c in _per_categoria(self.db, self.user_id, mese, fine)
                        if cerca in c["categoria"].lower()
                    ),
                    2,
                )
            else:
                voce["entrate"], voce["uscite"] = _totali(self.db, self.user_id, mese, fine)
            if fine < _ultimo_del_mese(mese):
                voce["nota"] = f"parziale, fino al {fine.day}"
            risultato.append(voce)
            mese = _mese_prima(mese)
        return {"mesi": list(reversed(risultato)), **({"categoria": categoria} if categoria else {})}

    def valuta_spesa(self, importo=None, **_) -> Dict[str, Any]:
        """
        Se una spesa è sostenibile, deciso qui e non dal modello.

        Margine = disponibile dopo le bollette − prezzo − spesa normale fino a
        fine mese. Sostenibile se resta almeno una mensilità di uscite, per
        gli imprevisti; attenzione se resta meno; non sostenibile se non resta
        niente. Il modello spiega il risultato, ma non lo cambia: nelle prove
        diceva «non sostenibile» anche con margini ampi, per prudenza.
        """
        try:
            prezzo = abs(float(str(importo).replace(",", ".")))
        except (TypeError, ValueError):
            return {"errore": "Serve il prezzo in euro, anche stimato."}
        return valuta(self.riepilogo(), prezzo)

    def strumenti(self) -> Dict[str, Callable[..., Dict[str, Any]]]:
        return {
            "valuta_spesa": self.valuta_spesa,
            "spese_per_categoria": self.spese_per_categoria,
            "cerca_movimenti": self.cerca_movimenti,
            "andamento_mensile": self.andamento_mensile,
        }


_DATA = {"type": "string", "description": "Data nel formato AAAA-MM-GG."}

DEFINIZIONI_STRUMENTI = [
    {
        "name": "valuta_spesa",
        "description": (
            "Valuta se una spesa è sostenibile e restituisce il calcolo e il verdetto. "
            "Chiamalo sempre quando la domanda è se ci si può permettere qualcosa, con il "
            "prezzo detto dall'utente o, se non lo dice, con una stima ragionevole."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "importo": {"type": "number", "description": "Prezzo in euro."},
            },
            "required": ["importo"],
        },
    },
    {
        "name": "spese_per_categoria",
        "description": (
            "Uscite di un periodo raggruppate per categoria, con numero di movimenti "
            "e budget mensile se impostato. Senza date: il mese in corso."
        ),
        "parameters": {
            "type": "object",
            "properties": {"dal": _DATA, "al": _DATA},
        },
    },
    {
        "name": "cerca_movimenti",
        "description": (
            "Cerca i movimenti per nome dell'esercente o causale, categoria, tipo e "
            "periodo. Restituisce quanti sono, i totali e i più recenti. Senza date: "
            "gli ultimi 90 giorni. Usalo per domande come «quanto spendo da Esselunga». "
            "Il testo può contenere più alternative separate da virgole: per un tipo di "
            "spesa cerca i nomi tipici, per esempio «netflix, spotify, disney, dazn, "
            "prime video, icloud» per gli abbonamenti."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "testo": {
                    "type": "string",
                    "description": "Parte del nome o della causale; più alternative separate da virgole.",
                },
                "categoria": {
                    "type": "string",
                    "description": "Nome della categoria, o «senza categoria».",
                },
                "tipo": {"type": "string", "enum": ["uscita", "entrata"]},
                "dal": _DATA,
                "al": _DATA,
                "limite": {"type": "integer", "description": f"Quanti mostrarne, al massimo {MAX_MOVIMENTI}."},
            },
        },
    },
    {
        "name": "andamento_mensile",
        "description": (
            "Entrate e uscite mese per mese, dal più vecchio al più recente; con una "
            "categoria, solo le uscite di quella. Per confronti e tendenze."
        ),
        "parameters": {
            "type": "object",
            "properties": {
                "mesi": {"type": "integer", "description": "Quanti mesi, da 1 a 24. Predefinito 6."},
                "categoria": {"type": "string", "description": "Nome della categoria."},
            },
        },
    },
]
