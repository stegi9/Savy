"""
Il saldo dalla banca, e i movimenti scritti a mano che la banca conferma.

Due cause, un solo sintomo: il saldo di Savy non coincideva con quello
della banca. La prima era un raddoppio — l'utente segna una spesa, la
banca la manda con un altro nome o un'altra data, e l'import la
aggiungeva di nuovo. La seconda è tutto il resto: un saldo di partenza
sbagliato, un movimento che non arriva mai. Alla prima si rimedia
riconoscendo il movimento; alla seconda, facendo seguire al conto il saldo
che la banca dichiara.
"""
from datetime import date, datetime, timedelta
from decimal import Decimal

from models.account import Account
from models.transaction import Transaction
from services.enable_banking import saldo_contabile
from tests.test_bank import (  # noqa: F401 - fixture usate per nome
    _collega,
    _conto,
    _tx,
    banca,
    chiave,
    intestazioni,
)

OGGI = date.today()


def _abbina(client, headers, **corpo):
    collegamento = _collega(client, headers)
    [conto_banca] = collegamento["accounts"]
    conto = _conto(client, headers)
    r = client.put(
        f"/api/v1/bank/links/{conto_banca['id']}",
        json={"account_id": conto, **corpo},
        headers=headers,
    )
    assert r.status_code == 200, r.text
    return conto, conto_banca["id"]


def _sync(client, headers, manual=True):
    r = client.post(
        "/api/v1/bank/sync", params={"manual": manual}, headers=headers
    )
    assert r.status_code == 200, r.text
    return r.json()


def _a_mano(client, headers, conto, merchant, importo, giorno, tipo="expense", **extra):
    r = client.post(
        "/api/v1/transactions/",
        json={
            "merchant": merchant,
            "amount": importo,
            "date": giorno.isoformat(),
            "account_id": conto,
            "transaction_type": tipo,
            "auto_categorize": False,
            **extra,
        },
        headers=headers,
    )
    assert r.status_code == 200, r.text
    return r.json()["data"]


def _movimenti(client, headers):
    return client.get("/api/v1/transactions/", headers=headers).json()["data"][
        "transactions"
    ]


def _descrivi(client, headers, conto):
    return next(
        c
        for c in client.get("/api/v1/accounts", headers=headers).json()["accounts"]
        if c["id"] == conto
    )


def _solo(banca, *transazioni):
    banca["transazioni"] = [list(transazioni)]


# ---------------------------------------------------------------------------
# Il saldo contabile fra quelli che la banca dà
# ---------------------------------------------------------------------------


def _voce(tipo, importo):
    return {"balance_type": tipo, "balance_amount": {"amount": importo, "currency": "EUR"}}


def test_si_usa_il_contabile_non_il_disponibile():
    """Il disponibile toglie i sospesi e aggiunge il fido: non è il saldo."""
    saldi = [_voce("ITAV", "3500.00"), _voce("CLBD", "1200.00")]
    assert saldo_contabile(saldi) == Decimal("1200.00")


def test_il_contabile_di_adesso_prima_di_quello_di_ieri():
    saldi = [_voce("CLBD", "1200.00"), _voce("ITBD", "1150.40")]
    assert saldo_contabile(saldi) == Decimal("1150.40")


def test_fra_voci_sconosciute_non_si_indovina():
    assert saldo_contabile([_voce("OTHR", "1"), _voce("PRCD", "2")]) is None
    assert saldo_contabile([_voce("OTHR", "7.50")]) == Decimal("7.50")
    assert saldo_contabile([{"balance_type": "ITBD", "balance_amount": {}}]) is None


# ---------------------------------------------------------------------------
# Scritto a mano, confermato dalla banca
# ---------------------------------------------------------------------------


def test_la_spesa_scritta_a_mano_non_entra_due_volte(test_client, intestazioni, banca):
    """
    Il caso che faceva scendere il saldo: stessa spesa, nome e data della
    banca diversi da quelli scritti dall'utente.
    """
    conto, _ = _abbina(test_client, intestazioni)
    a_mano = _a_mano(
        test_client, intestazioni, conto, "Spesa Esselunga", 62.40, OGGI - timedelta(days=3)
    )
    _solo(
        banca,
        _tx("62.40", "DBIT", (OGGI - timedelta(days=1)).isoformat(),
            causale="PAGAMENTO POS ESSELUNGA 1234 MILANO"),
    )

    esito = _sync(test_client, intestazioni)
    assert esito["imported"] == 0, esito
    assert esito["matched_manual"] == 1

    movimenti = _movimenti(test_client, intestazioni)
    assert len(movimenti) == 1
    # Resta quello dell'utente, con il suo nome e la sua data.
    assert movimenti[0]["id"] == a_mano["id"]
    assert movimenti[0]["merchant"] == "Spesa Esselunga"

    # E alla lettura successiva la banca lo riconosce dall'impronta.
    di_nuovo = _sync(test_client, intestazioni)
    assert di_nuovo["imported"] == 0 and di_nuovo["matched_manual"] == 0
    assert len(_movimenti(test_client, intestazioni)) == 1


def test_un_entrata_scritta_a_mano_non_entra_due_volte(test_client, intestazioni, banca):
    conto, _ = _abbina(test_client, intestazioni)
    _a_mano(test_client, intestazioni, conto, "Stipendio", 2150.00, OGGI, tipo="income")
    _solo(banca, _tx("2150.00", "CRDT", OGGI.isoformat(), "ACME SPA"))

    esito = _sync(test_client, intestazioni)
    assert esito["matched_manual"] == 1 and esito["imported"] == 0


def test_un_giroconto_scritto_a_mano_non_diventa_anche_una_spesa(
    test_client, intestazioni, banca, db_session
):
    conto, _ = _abbina(test_client, intestazioni)
    risparmio = test_client.post(
        "/api/v1/accounts",
        json={"name": "Risparmio", "account_type": "savings"},
        headers=intestazioni,
    ).json()["id"]
    _a_mano(
        test_client, intestazioni, conto, "Verso il risparmio", 300.00, OGGI,
        tipo="transfer", transfer_account_id=risparmio,
    )
    _solo(banca, _tx("300.00", "DBIT", OGGI.isoformat(), causale="BONIFICO A MARIO ROSSI"))

    esito = _sync(test_client, intestazioni)
    assert esito["matched_manual"] == 1 and esito["imported"] == 0
    assert db_session.query(Transaction).count() == 1


def test_una_spesa_diversa_dello_stesso_importo_troppo_lontana_entra(
    test_client, intestazioni, banca
):
    """Oltre la finestra di cinque giorni non è la stessa spesa."""
    conto, _ = _abbina(test_client, intestazioni)
    _a_mano(test_client, intestazioni, conto, "Esselunga", 62.40, OGGI - timedelta(days=12))
    _solo(banca, _tx("62.40", "DBIT", OGGI.isoformat(), "ESSELUNGA"))

    esito = _sync(test_client, intestazioni)
    assert esito["imported"] == 1 and esito["matched_manual"] == 0


def test_un_importo_diverso_non_e_la_stessa_spesa(test_client, intestazioni, banca):
    conto, _ = _abbina(test_client, intestazioni)
    _a_mano(test_client, intestazioni, conto, "Esselunga", 62.00, OGGI)
    _solo(banca, _tx("62.40", "DBIT", OGGI.isoformat(), "ESSELUNGA"))

    assert _sync(test_client, intestazioni)["imported"] == 1


def test_fra_due_candidati_vince_quello_con_il_nome_in_comune(
    test_client, intestazioni, banca
):
    conto, _ = _abbina(test_client, intestazioni)
    caffe = _a_mano(test_client, intestazioni, conto, "Caffè", 20.00, OGGI)
    benzina = _a_mano(test_client, intestazioni, conto, "Benzina Eni", 20.00, OGGI)
    _solo(banca, _tx("20.00", "DBIT", OGGI.isoformat(), causale="PAGAMENTO POS ENI STATION 55"))

    _sync(test_client, intestazioni)

    per_id = {m["id"]: m for m in _movimenti(test_client, intestazioni)}
    assert len(per_id) == 2
    assert per_id[benzina["id"]]["source"] == "bank"
    assert per_id[caffe["id"]]["source"] == "manual"


def test_cancellare_gli_importati_non_porta_via_quelli_scritti_a_mano(
    test_client, intestazioni, banca
):
    conto, _ = _abbina(test_client, intestazioni)
    _a_mano(test_client, intestazioni, conto, "Spesa", 62.40, OGGI)
    _solo(
        banca,
        _tx("62.40", "DBIT", OGGI.isoformat(), "ESSELUNGA"),
        _tx("9.90", "DBIT", OGGI.isoformat(), "NETFLIX"),
    )
    _sync(test_client, intestazioni)
    assert len(_movimenti(test_client, intestazioni)) == 2

    r = test_client.delete("/api/v1/transactions/imported", headers=intestazioni)
    assert r.status_code == 200, r.text

    rimasti = _movimenti(test_client, intestazioni)
    assert [m["merchant"] for m in rimasti] == ["Spesa"]


# ---------------------------------------------------------------------------
# Il saldo del conto segue quello della banca
# ---------------------------------------------------------------------------


def test_il_conto_prende_il_saldo_della_banca(test_client, intestazioni, banca):
    conto, _ = _abbina(test_client, intestazioni)
    _solo(banca, _tx("62.40", "DBIT", OGGI.isoformat(), "ESSELUNGA"))
    banca["saldi"] = [_voce("ITAV", "4000.00"), _voce("ITBD", "1234.56")]

    esito = _sync(test_client, intestazioni)
    assert esito["accounts"][0]["bank_balance"] == 1234.56

    descritto = _descrivi(test_client, intestazioni, conto)
    assert descritto["current_balance"] == 1234.56
    assert descritto["bank_balance"] == 1234.56
    assert descritto["bank_balance_at"] is not None
    # Il saldo dei movimenti resta disponibile: la differenza con quello
    # della banca è l'errore da cercare fra i movimenti.
    assert descritto["book_balance"] == -62.40


def test_una_spesa_scritta_dopo_si_vede_subito(test_client, intestazioni, banca):
    """Senza aspettare la banca: altrimenti sembrerebbe non cambiare niente."""
    conto, _ = _abbina(test_client, intestazioni)
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "1000.00")]
    _sync(test_client, intestazioni)

    _a_mano(test_client, intestazioni, conto, "Bar", 3.50, OGGI)

    assert _descrivi(test_client, intestazioni, conto)["current_balance"] == 996.50


def test_il_patrimonio_usa_il_saldo_della_banca(test_client, intestazioni, banca):
    conto, _ = _abbina(test_client, intestazioni)
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "1500.00")]
    _sync(test_client, intestazioni)

    riepilogo = test_client.get("/api/v1/accounts", headers=intestazioni).json()
    assert riepilogo["total_balance"] == 1500.00


def test_senza_saldo_dalla_banca_resta_quello_dei_movimenti(
    test_client, intestazioni, banca
):
    """Una banca che non dà il saldo non è un errore: i movimenti entrano."""
    conto, _ = _abbina(test_client, intestazioni)
    _solo(banca, _tx("62.40", "DBIT", OGGI.isoformat(), "ESSELUNGA"))
    banca["saldi"] = None

    esito = _sync(test_client, intestazioni)
    assert esito["errors"] == [] and esito["imported"] == 1

    descritto = _descrivi(test_client, intestazioni, conto)
    assert descritto["bank_balance"] is None
    assert descritto["current_balance"] == -62.40


def test_senza_l_utente_il_saldo_non_si_rilegge_a_ogni_giro(
    test_client, intestazioni, banca
):
    """Quattro letture al giorno, e i movimenti ne usano già una a giro."""
    _abbina(test_client, intestazioni)
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "1000.00")]

    def letture_saldo():
        return sum(1 for c in banca["chiamate"] if c[1].endswith("/balances"))

    _sync(test_client, intestazioni, manual=False)
    assert letture_saldo() == 1

    _sync(test_client, intestazioni, manual=False)
    assert letture_saldo() == 1, "letto di nuovo dopo pochi secondi"

    # Chiesto dall'utente, si rilegge sempre.
    _sync(test_client, intestazioni, manual=True)
    assert letture_saldo() == 2


def test_un_saldo_vecchio_si_rilegge_anche_da_solo(
    test_client, intestazioni, banca, db_session
):
    conto, _ = _abbina(test_client, intestazioni)
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "1000.00")]
    _sync(test_client, intestazioni, manual=False)

    riga = db_session.get(Account, conto)
    riga.bank_balance_at = datetime.utcnow() - timedelta(hours=13)
    db_session.commit()

    banca["saldi"] = [_voce("ITBD", "900.00")]
    _sync(test_client, intestazioni, manual=False)
    assert _descrivi(test_client, intestazioni, conto)["current_balance"] == 900.00


def test_spegnere_il_saldo_torna_ai_movimenti_senza_scollegare(
    test_client, intestazioni, banca
):
    conto, link = _abbina(test_client, intestazioni)
    _solo(banca, _tx("62.40", "DBIT", OGGI.isoformat(), "ESSELUNGA"))
    banca["saldi"] = [_voce("ITBD", "1234.56")]
    _sync(test_client, intestazioni)

    r = test_client.put(
        f"/api/v1/bank/links/{link}", json={"use_balance": False}, headers=intestazioni
    )
    assert r.status_code == 200, r.text
    [descritto_link] = r.json()["accounts"]
    assert descritto_link["use_balance"] is False
    # Spegnere il saldo non deve scollegare il conto.
    assert descritto_link["account_id"] == conto

    descritto = _descrivi(test_client, intestazioni, conto)
    assert descritto["bank_balance"] is None
    assert descritto["current_balance"] == -62.40

    # E le letture successive non lo riaccendono.
    _sync(test_client, intestazioni)
    assert _descrivi(test_client, intestazioni, conto)["bank_balance"] is None


def test_la_scelta_sul_saldo_sopravvive_al_rinnovo(test_client, intestazioni, banca):
    _, link = _abbina(test_client, intestazioni, use_balance=False)
    rinnovato = _collega(test_client, intestazioni)
    assert rinnovato["accounts"][0]["use_balance"] is False


def test_scollegare_la_banca_scorda_il_saldo(test_client, intestazioni, banca):
    conto, _ = _abbina(test_client, intestazioni)
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "1234.56")]
    _sync(test_client, intestazioni)

    [connessione] = test_client.get(
        "/api/v1/bank/connections", headers=intestazioni
    ).json()["connections"]
    test_client.delete(f"/api/v1/bank/connections/{connessione['id']}", headers=intestazioni)

    descritto = _descrivi(test_client, intestazioni, conto)
    assert descritto["bank_balance"] is None
    assert descritto["current_balance"] == 0.0


def test_un_conto_investimento_non_segue_il_saldo_della_banca(
    test_client, intestazioni, banca
):
    """Il valore di un investimento è il portafoglio, non la liquidità."""
    conto, _ = _abbina(test_client, intestazioni)
    test_client.put(
        f"/api/v1/accounts/{conto}",
        json={"account_type": "investment"},
        headers=intestazioni,
    )
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "50.00")]
    _sync(test_client, intestazioni)

    assert _descrivi(test_client, intestazioni, conto)["bank_balance"] is None


def test_una_spesa_non_ancora_contabilizzata_conta_sul_saldo(
    test_client, intestazioni, banca
):
    """
    Scritta prima dell'aggiornamento, ma la banca non l'ha ancora: il suo
    saldo non la contiene, quello di Savy sì.
    """
    conto, _ = _abbina(test_client, intestazioni)
    _a_mano(test_client, intestazioni, conto, "Ristorante", 45.00, OGGI - timedelta(days=1))
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "1000.00")]
    _sync(test_client, intestazioni)

    assert _descrivi(test_client, intestazioni, conto)["current_balance"] == 955.00


def test_un_vecchio_doppione_non_sposta_il_saldo_della_banca(
    test_client, intestazioni, banca, db_session
):
    """
    I raddoppi di prima di questa correzione restano fra i movimenti, ma
    il saldo non se ne accorge: una spesa scritta a mano settimane fa, se
    la banca l'aveva, è già dentro il suo numero.
    """
    conto, _ = _abbina(test_client, intestazioni)
    _a_mano(test_client, intestazioni, conto, "Spesa", 62.40, OGGI - timedelta(days=20))
    _solo(banca)
    banca["saldi"] = [_voce("ITBD", "1000.00")]
    _sync(test_client, intestazioni)

    descritto = _descrivi(test_client, intestazioni, conto)
    assert descritto["current_balance"] == 1000.00
    # Il saldo dei movimenti invece lo vede: è così che l'app lo segnala.
    assert descritto["book_balance"] == -62.40


# ---------------------------------------------------------------------------
# Riallineare a richiesta
# ---------------------------------------------------------------------------


def _riallinea(client, headers, link):
    return client.post(f"/api/v1/bank/links/{link}/balance", headers=headers)


def test_riallineare_porta_savy_al_saldo_della_banca(test_client, intestazioni, banca):
    conto, link = _abbina(test_client, intestazioni)
    banca["saldi"] = [_voce("ITAV", "1300.00"), _voce("ITBD", "1234.56")]

    r = _riallinea(test_client, intestazioni, link)

    assert r.status_code == 200, r.text
    esito = r.json()
    assert esito["aligned"] is True
    assert esito["reason"] is None
    assert esito["booked"] == 1234.56
    # Il disponibile si mostra per spiegare la differenza con l'app della
    # banca, ma non si usa.
    assert esito["available"] == 1300.00
    assert esito["savy_after"] == 1234.56
    assert _descrivi(test_client, intestazioni, conto)["current_balance"] == 1234.56


def test_senza_saldo_dalla_banca_dice_perche(test_client, intestazioni, banca):
    conto, link = _abbina(test_client, intestazioni)
    banca["saldi"] = []
    prima = _descrivi(test_client, intestazioni, conto)["current_balance"]

    esito = _riallinea(test_client, intestazioni, link).json()

    assert esito["aligned"] is False
    assert "non ha dato il saldo" in esito["reason"]
    assert _descrivi(test_client, intestazioni, conto)["current_balance"] == prima


def test_con_il_saldo_spento_non_lo_riaccende_di_nascosto(
    test_client, intestazioni, banca
):
    conto, link = _abbina(test_client, intestazioni, use_balance=False)
    banca["saldi"] = [_voce("ITBD", "999.00")]

    esito = _riallinea(test_client, intestazioni, link).json()

    assert esito["aligned"] is False
    assert "spento" in esito["reason"]
    assert esito["booked"] == 999.00
    assert _descrivi(test_client, intestazioni, conto)["bank_balance"] is None


def test_un_conto_non_abbinato_non_si_riallinea(test_client, intestazioni, banca):
    collegamento = _collega(test_client, intestazioni)
    [conto_banca] = collegamento["accounts"]

    r = _riallinea(test_client, intestazioni, conto_banca["id"])

    assert r.status_code == 400
    assert "non è abbinato" in r.json()["detail"]


def test_il_conto_di_un_altro_non_si_riallinea(
    test_client, intestazioni, banca, crea_utente
):
    _, link = _abbina(test_client, intestazioni)
    # Il token è dell'estraneo; le credenziali della banca restano quelle
    # della prova, perché si vuole vedere il controllo sul proprietario.
    estraneo = {**intestazioni, **crea_utente("estraneo")}

    r = _riallinea(test_client, estraneo, link)

    assert r.status_code == 404
