"""
Collegamento alla banca con Enable Banking, contro un'API finta.

La finta verifica il JWT con la chiave pubblica, come fa quella vera: un
errore nella firma o nelle intestazioni fa fallire i test invece di
scoprirsi al primo tentativo reale.
"""
import base64
import json
from datetime import date, datetime, timedelta

import httpx
import jwt
import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import rsa

import services.enable_banking as eb
from config import settings

APP_ID = "aaaaaaaa-bbbb-cccc-dddd-eeeeeeeeeeee"
RITORNO = "http://testserver/api/v1/bank/callback"


@pytest.fixture(scope="module")
def chiave():
    privata = rsa.generate_private_key(public_exponent=65537, key_size=2048)
    pem = privata.private_bytes(
        serialization.Encoding.PEM,
        serialization.PrivateFormat.PKCS8,
        serialization.NoEncryption(),
    ).decode()
    return privata, pem


def _tx(importo, verso, giorno, controparte=None, causale=None, stato="BOOK"):
    t = {
        "transaction_amount": {"amount": importo, "currency": "EUR"},
        "credit_debit_indicator": verso,
        "booking_date": giorno,
        "status": stato,
    }
    if controparte:
        t["creditor" if verso == "DBIT" else "debtor"] = {"name": controparte}
    if causale:
        t["remittance_information"] = [causale]
    return t


@pytest.fixture
def banca(monkeypatch, chiave):
    """Enable Banking finto: registra le chiamate e risponde come l'API."""
    oggi = date.today()
    stato = {
        "chiamate": [],
        "errore": None,
        # I saldi che la banca dichiara. Spenti di norma: una banca che non
        # li dà è un caso vero, e i test che non li riguardano restano
        # quelli di prima.
        "saldi": None,
        "application": {
            "name": "Savy personale",
            "environment": "PRODUCTION",
            "active": True,
            "redirect_urls": [RITORNO],
        },
        "conti": [
            {
                "uid": "uid-corrente",
                "account_id": {"iban": "IT60X0542811101000000123456"},
                "name": "Conto corrente",
                "currency": "EUR",
                "identification_hash": "hash-corrente",
            }
        ],
        # Due pagine, per verificare che si segua continuation_key.
        "transazioni": [
            [
                _tx("62.40", "DBIT", (oggi - timedelta(days=3)).isoformat(), "ESSELUNGA"),
                _tx("2150.00", "CRDT", (oggi - timedelta(days=2)).isoformat(), "ACME SPA",
                    "Stipendio settembre"),
            ],
            [
                _tx("19.90", "DBIT", (oggi - timedelta(days=1)).isoformat(),
                    causale="PAGAMENTO POS TRENITALIA"),
                _tx("5.00", "DBIT", oggi.isoformat(), "BAR", stato="PDNG"),
            ],
        ],
    }

    def gestore(request: httpx.Request) -> httpx.Response:
        token = request.headers["Authorization"].split(" ", 1)[1]
        assert jwt.get_unverified_header(token)["kid"] == APP_ID
        jwt.decode(
            token,
            chiave[0].public_key(),
            algorithms=["RS256"],
            audience="api.enablebanking.com",
            issuer="enablebanking.com",
        )
        corpo = json.loads(request.content) if request.content else None
        stato["chiamate"].append(
            (request.method, request.url.path, dict(request.url.params), corpo)
        )
        if stato["errore"]:
            return httpx.Response(stato["errore"], json={"message": "rifiutato"})

        percorso = request.url.path
        if percorso == "/application":
            return httpx.Response(200, json=stato["application"])
        if percorso == "/aspsps":
            return httpx.Response(200, json={"aspsps": [{
                "name": "Intesa Sanpaolo",
                "country": "IT",
                "logo": "https://example.com/intesa.png",
                "maximum_consent_validity": 180 * 86400,
            }]})
        if percorso == "/auth":
            return httpx.Response(200, json={
                "url": "https://auth.enablebanking.com/ais/start?sessionid=x",
                "authorization_id": "auth-1",
            })
        if percorso == "/sessions" and request.method == "POST":
            scadenza = datetime.utcnow() + timedelta(days=180)
            return httpx.Response(200, json={
                "session_id": "sessione-1",
                "accounts": stato["conti"],
                "access": {"valid_until": scadenza.isoformat() + "+00:00"},
            })
        if percorso.startswith("/sessions/"):
            return httpx.Response(200, json={})
        if percorso.startswith("/accounts/") and percorso.endswith("/balances"):
            if stato["saldi"] is None:
                return httpx.Response(404, json={"message": "sconosciuto"})
            return httpx.Response(200, json={"balances": stato["saldi"]})
        if percorso.startswith("/accounts/"):
            indice = int(request.url.params.get("continuation_key") or 0)
            pagine = stato["transazioni"]
            return httpx.Response(200, json={
                "transactions": pagine[indice],
                "continuation_key": str(indice + 1) if indice + 1 < len(pagine) else None,
            })
        return httpx.Response(404, json={"message": "sconosciuto"})

    monkeypatch.setattr(eb, "transport", httpx.MockTransport(gestore))
    return stato


@pytest.fixture
def intestazioni(auth_headers, chiave):
    return {
        **auth_headers,
        eb.HEADER_APP_ID: APP_ID,
        eb.HEADER_KEY: base64.b64encode(chiave[1].encode()).decode(),
    }


def _conto(client, headers):
    return client.get("/api/v1/accounts", headers=headers).json()["accounts"][0]["id"]


def _collega(client, headers):
    avvio = client.post(
        "/api/v1/bank/auth", json={"aspsp_name": "Intesa Sanpaolo"}, headers=headers
    )
    assert avvio.status_code == 200, avvio.text
    stato = avvio.json()["state"]
    pagina = client.get("/api/v1/bank/callback", params={"state": stato, "code": "codice-1"})
    assert pagina.status_code == 200 and "torna su Savy" in pagina.text
    collegamento = client.post(
        "/api/v1/bank/connections", json={"state": stato}, headers=headers
    )
    assert collegamento.status_code == 200, collegamento.text
    return collegamento.json()


# ---------------------------------------------------------------------------


def test_verifica_applicazione_pronta(test_client, intestazioni, banca):
    r = test_client.post("/api/v1/bank/verify", headers=intestazioni)
    assert r.status_code == 200, r.text
    assert r.json()["ok"] is True
    assert r.json()["redirect_url"] == RITORNO


def test_verifica_spiega_cosa_manca(test_client, intestazioni, banca):
    banca["application"].update(environment="SANDBOX", active=False, redirect_urls=[])
    esito = test_client.post("/api/v1/bank/verify", headers=intestazioni).json()
    assert esito["ok"] is False
    testo = " ".join(esito["problems"])
    assert "Sandbox" in testo
    assert "Activate by linking accounts" in testo
    assert RITORNO in testo


def test_chiave_non_valida(test_client, auth_headers):
    r = test_client.post(
        "/api/v1/bank/verify",
        headers={
            **auth_headers,
            eb.HEADER_APP_ID: APP_ID,
            eb.HEADER_KEY: base64.b64encode(b"non una chiave").decode(),
        },
    )
    assert r.status_code == 400
    assert ".pem" in r.json()["detail"]


def test_un_401_di_enable_banking_non_disconnette_da_savy(test_client, intestazioni, banca):
    """L'app tratta ogni 401 come sessione di Savy scaduta."""
    banca["errore"] = 401
    r = test_client.get("/api/v1/bank/aspsps", headers=intestazioni)
    assert r.status_code == 400
    assert "credenziali" in r.json()["detail"]


def test_flusso_completo_e_sincronizzazione(test_client, intestazioni, banca):
    collegamento = _collega(test_client, intestazioni)
    assert collegamento["aspsp_name"] == "Intesa Sanpaolo"
    assert collegamento["days_left"] >= 179
    [conto_banca] = collegamento["accounts"]
    assert conto_banca["iban"] == "•••• 3456"
    assert conto_banca["account_id"] is None

    # Senza abbinamento non entra niente.
    vuota = test_client.post("/api/v1/bank/sync", headers=intestazioni).json()
    assert vuota["imported"] == 0 and vuota["accounts"] == []

    conto = _conto(test_client, intestazioni)
    r = test_client.put(
        f"/api/v1/bank/links/{conto_banca['id']}",
        json={"account_id": conto},
        headers=intestazioni,
    )
    assert r.status_code == 200, r.text

    esito = test_client.post("/api/v1/bank/sync", headers=intestazioni).json()
    # Tre contabilizzati su due pagine; quello in attesa si salta.
    assert esito["imported"] == 3, esito
    assert esito["errors"] == [] and esito["expired"] == []

    movimenti = test_client.get(
        "/api/v1/transactions/", headers=intestazioni
    ).json()["data"]["transactions"]
    per_esercente = {m["merchant"]: m for m in movimenti}
    assert per_esercente["ESSELUNGA"]["transaction_type"] == "expense"
    assert per_esercente["ESSELUNGA"]["amount"] == 62.4
    assert per_esercente["ACME SPA"]["transaction_type"] == "income"
    assert per_esercente["ACME SPA"]["description"] == "Stipendio settembre · ACME SPA"
    # Senza controparte, l'esercente è la causale.
    assert "PAGAMENTO POS TRENITALIA" in per_esercente

    prima = [c for c in banca["chiamate"] if c[1].startswith("/accounts/")][0]
    assert prima[2]["date_from"] == max(date.today() - timedelta(days=90), settings.movimenti_dal).isoformat()

    # La seconda volta si rilegge solo l'ultima settimana, senza doppioni.
    banca["chiamate"].clear()
    di_nuovo = test_client.post("/api/v1/bank/sync", headers=intestazioni).json()
    assert di_nuovo["imported"] == 0
    assert di_nuovo["skipped_duplicates"] == 3
    seconda = [c for c in banca["chiamate"] if c[1].startswith("/accounts/")][0]
    assert seconda[2]["date_from"] == (date.today() - timedelta(days=7)).isoformat()


def test_rinnovo_del_consenso_mantiene_abbinamento(test_client, intestazioni, banca):
    collegamento = _collega(test_client, intestazioni)
    conto = _conto(test_client, intestazioni)
    test_client.put(
        f"/api/v1/bank/links/{collegamento['accounts'][0]['id']}",
        json={"account_id": conto},
        headers=intestazioni,
    )

    # La nuova sessione dà un uid diverso allo stesso conto.
    banca["conti"][0]["uid"] = "uid-nuovo"
    rinnovato = _collega(test_client, intestazioni)

    elenco = test_client.get("/api/v1/bank/connections", headers=intestazioni).json()
    assert len(elenco["connections"]) == 1
    assert rinnovato["accounts"][0]["account_id"] == conto


def test_consenso_scaduto_non_chiama_la_banca(test_client, intestazioni, banca, db_session):
    from models.bank import BankConnection

    _collega(test_client, intestazioni)
    riga = db_session.query(BankConnection).one()
    riga.valid_until = datetime.utcnow() - timedelta(days=1)
    db_session.commit()

    banca["chiamate"].clear()
    esito = test_client.post("/api/v1/bank/sync", headers=intestazioni).json()
    assert esito["expired"] == ["Intesa Sanpaolo"]
    assert banca["chiamate"] == []


def test_la_banca_nega_il_consenso(test_client, intestazioni, banca):
    stato = test_client.post(
        "/api/v1/bank/auth", json={"aspsp_name": "Intesa Sanpaolo"}, headers=intestazioni
    ).json()["state"]
    pagina = test_client.get(
        "/api/v1/bank/callback",
        params={"state": stato, "error": "access_denied", "error_description": "Annullato."},
    )
    assert "non ha dato il consenso" in pagina.text

    r = test_client.get(f"/api/v1/bank/auth/{stato}", headers=intestazioni)
    assert r.json() == {"status": "error", "message": "Annullato."}


def test_richiamata_sconosciuta(test_client):
    pagina = test_client.get("/api/v1/bank/callback", params={"state": "inventato", "code": "x"})
    assert pagina.status_code == 200
    assert "non riconosciuto" in pagina.text


def test_un_altro_utente_non_tocca_il_collegamento(test_client, intestazioni, banca):
    collegamento = _collega(test_client, intestazioni)

    registrazione = test_client.post(
        "/api/v1/auth/register",
        json={"email": "altro@example.com", "password": "AltraPass123!", "full_name": "Altro"},
    )
    assert registrazione.status_code == 201, registrazione.text
    altro = {"Authorization": f"Bearer {registrazione.json()['access_token']}"}

    assert test_client.get("/api/v1/bank/connections", headers=altro).json() == {
        "connections": []
    }
    r = test_client.put(
        f"/api/v1/bank/links/{collegamento['accounts'][0]['id']}",
        json={"account_id": None},
        headers=altro,
    )
    assert r.status_code == 404
    r = test_client.delete(
        f"/api/v1/bank/connections/{collegamento['id']}", headers=altro
    )
    assert r.status_code == 404


def _autorizza(client, headers):
    avvio = client.post(
        "/api/v1/bank/auth", json={"aspsp_name": "Intesa Sanpaolo"}, headers=headers
    )
    assert avvio.status_code == 200, avvio.text
    return avvio.json()["state"]


def test_un_rifiuto_dopo_il_consenso_non_lo_cancella(test_client, intestazioni, banca):
    """La pagina della banca aperta due volte: il primo giro dà il consenso,
    il secondo, lasciato a metà, torna indietro con un errore. Il consenso
    già ricevuto deve restare valido."""
    stato = _autorizza(test_client, intestazioni)
    test_client.get("/api/v1/bank/callback", params={"state": stato, "code": "codice-1"})
    pagina = test_client.get(
        "/api/v1/bank/callback",
        params={"state": stato, "error": "access_denied", "error_description": "Annullato."},
    )
    assert "torna su Savy" in pagina.text

    assert test_client.get(f"/api/v1/bank/auth/{stato}", headers=intestazioni).json() == {
        "status": "authorized"
    }
    r = test_client.post("/api/v1/bank/connections", json={"state": stato}, headers=intestazioni)
    assert r.status_code == 200, r.text


def test_completare_due_volte_restituisce_lo_stesso_collegamento(
    test_client, intestazioni, banca
):
    stato = _autorizza(test_client, intestazioni)
    test_client.get("/api/v1/bank/callback", params={"state": stato, "code": "codice-1"})

    primo = test_client.post(
        "/api/v1/bank/connections", json={"state": stato}, headers=intestazioni
    )
    assert primo.status_code == 200, primo.text

    # L'app, riaperta, chiede di nuovo: niente «scaduto», né una seconda
    # chiamata alla banca con un codice che vale una volta sola.
    sessioni_prima = [c for c in banca["chiamate"] if c[1] == "/sessions"]
    stato_dopo = test_client.get(f"/api/v1/bank/auth/{stato}", headers=intestazioni).json()
    assert stato_dopo == {"status": "connected"}
    secondo = test_client.post(
        "/api/v1/bank/connections", json={"state": stato}, headers=intestazioni
    )
    assert secondo.status_code == 200, secondo.text
    assert secondo.json()["id"] == primo.json()["id"]
    assert [c for c in banca["chiamate"] if c[1] == "/sessions"] == sessioni_prima


def test_errore_della_banca_resta_leggibile(test_client, intestazioni, banca):
    """Se Enable Banking rifiuta la sessione, chi richiede l'esito dopo deve
    leggere quel messaggio, non «collegamento scaduto»."""
    stato = _autorizza(test_client, intestazioni)
    test_client.get("/api/v1/bank/callback", params={"state": stato, "code": "codice-1"})

    banca["errore"] = 403
    r = test_client.post("/api/v1/bank/connections", json={"state": stato}, headers=intestazioni)
    assert r.status_code == 400
    messaggio = r.json()["detail"]
    assert "rifiutato" in messaggio

    banca["errore"] = None
    esito = test_client.get(f"/api/v1/bank/auth/{stato}", headers=intestazioni).json()
    assert esito == {"status": "error", "message": messaggio}


def test_nessun_conto_condiviso_resta_leggibile(test_client, intestazioni, banca):
    banca["conti"] = []
    stato = _autorizza(test_client, intestazioni)
    test_client.get("/api/v1/bank/callback", params={"state": stato, "code": "codice-1"})

    r = test_client.post("/api/v1/bank/connections", json={"state": stato}, headers=intestazioni)
    assert r.status_code == 400
    esito = test_client.get(f"/api/v1/bank/auth/{stato}", headers=intestazioni).json()
    assert esito["status"] == "error"
    assert "Link accounts" in esito["message"]


def _abbina(client, headers, collegamento):
    conto = _conto(client, headers)
    r = client.put(
        f"/api/v1/bank/links/{collegamento['accounts'][0]['id']}",
        json={"account_id": conto},
        headers=headers,
    )
    assert r.status_code == 200, r.text
    return conto


def _sincronizza(client, headers):
    r = client.post("/api/v1/bank/sync", headers=headers)
    assert r.status_code == 200, r.text
    return r.json()


def test_la_stessa_voce_ripetuta_dalla_banca_entra_una_volta(
    test_client, intestazioni, banca
):
    voce = {**_tx("12.00", "DBIT", date.today().isoformat(), "FARMACIA"),
            "entry_reference": "E-1"}
    # A cavallo fra due pagine la banca ripete la stessa voce.
    banca["transazioni"] = [[voce], [dict(voce)]]
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))

    esito = _sincronizza(test_client, intestazioni)
    assert esito["imported"] == 1
    [conto] = esito["accounts"]
    assert conto["received"] == 1 and conto["repeated"] == 1


def test_esito_dice_periodo_e_origine(test_client, intestazioni, banca):
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    oggi = date.today()

    [conto] = _sincronizza(test_client, intestazioni)["accounts"]
    assert conto["requested_from"] == max(oggi - timedelta(days=90), settings.movimenti_dal).isoformat()
    assert conto["first_date"] == (oggi - timedelta(days=3)).isoformat()
    assert conto["last_date"] == (oggi - timedelta(days=1)).isoformat()
    assert conto["received"] == 3 and conto["pending"] == 1

    movimenti = test_client.get(
        "/api/v1/transactions/", headers=intestazioni
    ).json()["data"]["transactions"]
    assert {m["source"] for m in movimenti} == {"bank"}


def test_descrizione_cambiata_con_lo_stesso_codice_non_raddoppia(
    test_client, intestazioni, banca
):
    ieri = (date.today() - timedelta(days=1)).isoformat()
    banca["transazioni"] = [[{
        **_tx("30.00", "DBIT", ieri, causale="PAGAMENTO POS 1234 ESSELUNGA"),
        "entry_reference": "R-9",
    }]]
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    assert _sincronizza(test_client, intestazioni)["imported"] == 1

    # Alla lettura dopo, la banca ha riscritto la causale.
    banca["transazioni"] = [[{
        **_tx("30.00", "DBIT", ieri, causale="ESSELUNGA SPA MILANO"),
        "entry_reference": "R-9",
    }]]
    di_nuovo = _sincronizza(test_client, intestazioni)
    assert di_nuovo["imported"] == 0
    assert di_nuovo["skipped_duplicates"] == 1


def test_eliminare_gli_importati_fa_riscaricare_i_90_giorni(
    test_client, intestazioni, banca
):
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    assert _sincronizza(test_client, intestazioni)["imported"] == 3

    r = test_client.delete("/api/v1/transactions/imported", headers=intestazioni)
    assert r.json()["data"]["deleted"] == 3

    banca["chiamate"].clear()
    assert _sincronizza(test_client, intestazioni)["imported"] == 3
    lettura = [c for c in banca["chiamate"] if c[1].startswith("/accounts/")][0]
    assert lettura[2]["date_from"] == max(date.today() - timedelta(days=90), settings.movimenti_dal).isoformat()


@pytest.mark.parametrize("indicatore", ["DBIT", "DRWT", "DBDT", "dbit"])
def test_ogni_addebito_e_un_uscita(indicatore):
    """L'importo arriva sempre positivo: il verso lo dà solo l'indicatore.
    Riconoscerne una sola sigla trasformava ogni spesa in un'entrata."""
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "12.50"},
        "credit_debit_indicator": indicatore,
        "booking_date": "2026-09-01",
        "creditor": {"name": "FARMACIA"},
    })
    assert riga.amount == -12.5
    assert riga.merchant == "FARMACIA"


def test_accredito_e_un_entrata():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "1500.00"},
        "credit_debit_indicator": "CRDT",
        "booking_date": "2026-09-01",
        "debtor": {"name": "ACME"},
    })
    assert riga.amount == 1500.0


def test_riga_da_transazione_segno_senza_indicatore():
    riga = eb.riga_da_transazione(
        {"transaction_amount": {"amount": "-12.50"}, "value_date": "2026-09-01"}
    )
    assert riga.amount == -12.5
    assert riga.merchant == "Movimento bancario"


# ---------------------------------------------------------------------------
# Novità di Enable Banking (settembre 2026)


def test_il_consenso_non_chiede_lo_storico_oltre_90_giorni(test_client, intestazioni, banca):
    """Savy non legge mai più di 90 giorni: chiedere lo storico lungo
    costerebbe all'utente un'autenticazione in più, per niente."""
    _collega(test_client, intestazioni)
    [avvio] = [c for c in banca["chiamate"] if c[1] == "/auth"]
    assert avvio[3]["access"]["transactions_extended_history"] is False


def test_descrizione_completa_anche_senza_controparte():
    causale = "PAGAMENTO POS ESSELUNGA MILANO " + "X" * 300
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "30.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-01",
        "remittance_information": [causale],
    })
    # Il nome resta quello di prima, la descrizione è tutta la causale.
    assert riga.merchant == causale[:255]
    assert riga.description == causale


def test_descrizione_aggiunge_nota_e_tipo_di_operazione():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "1500.00"},
        "credit_debit_indicator": "CRDT",
        "booking_date": "2026-09-01",
        "debtor": {"name": "ACME SPA"},
        "remittance_information": ["Stipendio", "  settembre  2026 "],
        "note": "Bonifico ricevuto",
        # Già scritto nella nota: non si ripete.
        "bank_transaction_code": {"description": "bonifico"},
    })
    assert riga.merchant == "ACME SPA"
    assert riga.description == "Stipendio settembre 2026 · ACME SPA · Bonifico ricevuto"


def test_descrizione_assente_se_la_banca_non_scrive_niente():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "12.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-01",
    })
    assert riga.description is None


def test_bonifico_porta_il_beneficiario_nella_descrizione():
    """La causale dice solo «BONIFICO DISPOSTO A»: il beneficiario la
    banca lo manda a parte."""
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "250.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-01",
        "creditor": {"name": "MARIO ROSSI"},
        "remittance_information": ["BONIFICO DISPOSTO A"],
    })
    assert riga.merchant == "MARIO ROSSI"
    assert riga.description == "BONIFICO DISPOSTO A · MARIO ROSSI"


def test_causale_come_testo_unico():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "9.90"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-01",
        "remittance_information": "PAGAMENTO POS SPOTIFY",
    })
    assert riga.merchant == "PAGAMENTO POS SPOTIFY"


def test_la_sincronizzazione_completa_le_descrizioni_mancanti(
    test_client, intestazioni, banca, db_session
):
    from models.transaction import Transaction

    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    _sincronizza(test_client, intestazioni)

    # Com'erano prima: il movimento senza controparte senza descrizione, e
    # uno a cui l'utente ha scritto la sua.
    for t in db_session.query(Transaction):
        if t.merchant == "PAGAMENTO POS TRENITALIA":
            t.description = None
        elif t.merchant == "ACME SPA":
            t.description = "La mia nota"
    db_session.commit()

    di_nuovo = _sincronizza(test_client, intestazioni)
    assert di_nuovo["imported"] == 0
    db_session.expire_all()
    per_esercente = {t.merchant: t for t in db_session.query(Transaction)}
    assert per_esercente["PAGAMENTO POS TRENITALIA"].description == "PAGAMENTO POS TRENITALIA"
    assert per_esercente["ACME SPA"].description == "La mia nota"


def test_la_sincronizzazione_completa_le_descrizioni_troncate(
    test_client, intestazioni, banca, db_session
):
    """Una descrizione che è solo un pezzo del testo della banca la scrisse
    la banca: si completa."""
    from models.transaction import Transaction

    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    _sincronizza(test_client, intestazioni)
    acme = db_session.query(Transaction).filter(Transaction.merchant == "ACME SPA").one()
    acme.description = "Stipendio settembre"
    db_session.commit()

    _sincronizza(test_client, intestazioni)
    db_session.expire_all()
    acme = db_session.query(Transaction).filter(Transaction.merchant == "ACME SPA").one()
    assert acme.description == "Stipendio settembre · ACME SPA"


def _codici(oggi, esselunga_giorno, esselunga_codice, extra=()):
    return [[
        {**_tx("12.00", "DBIT", (oggi - timedelta(days=3)).isoformat(), "FARMACIA"),
         "entry_reference": "F-1"},
        {**_tx("30.00", "DBIT", esselunga_giorno.isoformat(),
               causale="PAGAMENTO POS ESSELUNGA"),
         "entry_reference": esselunga_codice},
        *extra,
    ]]


def test_codice_cambiato_dalla_banca_non_raddoppia(test_client, intestazioni, banca):
    """Enable Banking crea il codice dal giorno di contabilizzazione: se la
    banca lo corregge, lo stesso movimento torna con un codice nuovo."""
    oggi = date.today()
    banca["transazioni"] = _codici(oggi, oggi - timedelta(days=2), "GEN-1")
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    assert _sincronizza(test_client, intestazioni)["imported"] == 2

    banca["transazioni"] = _codici(oggi, oggi - timedelta(days=1), "GEN-2")
    di_nuovo = _sincronizza(test_client, intestazioni)
    assert di_nuovo["imported"] == 0
    assert di_nuovo["recoded"] == 1
    assert di_nuovo["skipped_duplicates"] == 2

    movimenti = test_client.get(
        "/api/v1/transactions/", headers=intestazioni
    ).json()["data"]["transactions"]
    assert len(movimenti) == 2

    # Da ora lo si riconosce dal codice nuovo.
    ancora = _sincronizza(test_client, intestazioni)
    assert ancora["imported"] == 0 and ancora["recoded"] == 0


def test_un_secondo_movimento_uguale_entra(test_client, intestazioni, banca):
    """Se il vecchio codice c'è ancora, quello nuovo è un'altra spesa."""
    oggi = date.today()
    banca["transazioni"] = _codici(oggi, oggi - timedelta(days=2), "GEN-1")
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    _sincronizza(test_client, intestazioni)

    seconda = {**_tx("30.00", "DBIT", (oggi - timedelta(days=1)).isoformat(),
                     causale="PAGAMENTO POS ESSELUNGA"), "entry_reference": "GEN-2"}
    banca["transazioni"] = _codici(oggi, oggi - timedelta(days=2), "GEN-1", [seconda])
    di_nuovo = _sincronizza(test_client, intestazioni)
    assert di_nuovo["imported"] == 1 and di_nuovo["recoded"] == 0


def test_un_movimento_diverso_dello_stesso_importo_entra(test_client, intestazioni, banca):
    """Sparito un movimento, uno nuovo dello stesso importo ma da un altro
    esercente non è lo stesso: entra, e il vecchio resta."""
    oggi = date.today()
    banca["transazioni"] = _codici(oggi, oggi - timedelta(days=2), "GEN-1")
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    _sincronizza(test_client, intestazioni)

    banca["transazioni"] = [[
        {**_tx("12.00", "DBIT", (oggi - timedelta(days=3)).isoformat(), "FARMACIA"),
         "entry_reference": "F-1"},
        {**_tx("30.00", "DBIT", (oggi - timedelta(days=1)).isoformat(),
               causale="PAGAMENTO POS CONAD"), "entry_reference": "GEN-2"},
    ]]
    di_nuovo = _sincronizza(test_client, intestazioni)
    assert di_nuovo["imported"] == 1 and di_nuovo["recoded"] == 0


def test_lettura_interrotta_non_cerca_codici_cambiati(
    test_client, intestazioni, banca, monkeypatch
):
    """Se la banca non ha mandato tutto, un movimento mancante non vuol
    dire che sia cambiato."""
    oggi = date.today()
    banca["transazioni"] = _codici(oggi, oggi - timedelta(days=2), "GEN-1")
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    _sincronizza(test_client, intestazioni)

    monkeypatch.setattr(eb, "MAX_PAGINE", 1)
    banca["transazioni"] = _codici(oggi, oggi - timedelta(days=1), "GEN-2") + [[]]
    di_nuovo = _sincronizza(test_client, intestazioni)
    assert di_nuovo["recoded"] == 0 and di_nuovo["imported"] == 1


def test_descrizione_con_tutti_i_campi_della_banca():
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "250.00"},
        "credit_debit_indicator": "DBIT",
        "booking_date": "2026-09-01",
        "remittance_information": ["BONIFICO DISPOSTO A"],
        "ultimate_creditor": {"name": "MARIO ROSSI"},
        "creditor_account": {"iban": "IT60X0542811101000000123456"},
        "reference_number": "CRO 0123456789",
    })
    assert riga.description == (
        "BONIFICO DISPOSTO A · MARIO ROSSI · IBAN IT60X0542811101000000123456"
        " · Rif. CRO 0123456789"
    )


def test_i_dati_della_banca_si_conservano(test_client, intestazioni, banca, db_session):
    from models.transaction import Transaction

    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    _sincronizza(test_client, intestazioni)
    acme = db_session.query(Transaction).filter(Transaction.merchant == "ACME SPA").one()
    assert acme.extra_data["dati_banca"]["debtor"] == {"name": "ACME SPA"}
    assert acme.extra_data["source"] == "bank"

    # Anche su un movimento salvato prima che si conservassero.
    acme.extra_data = {"source": "bank"}
    db_session.commit()
    _sincronizza(test_client, intestazioni)
    db_session.expire_all()
    acme = db_session.query(Transaction).filter(Transaction.merchant == "ACME SPA").one()
    assert acme.extra_data["dati_banca"]["remittance_information"] == ["Stipendio settembre"]


def test_l_app_legge_i_dati_originali_della_banca(test_client, intestazioni, banca):
    _abbina(test_client, intestazioni, _collega(test_client, intestazioni))
    _sincronizza(test_client, intestazioni)
    movimenti = test_client.get(
        "/api/v1/transactions/", headers=intestazioni
    ).json()["data"]["transactions"]
    acme = next(m for m in movimenti if m["merchant"] == "ACME SPA")

    r = test_client.get(f"/api/v1/transactions/{acme['id']}/bank-data", headers=intestazioni)
    assert r.status_code == 200, r.text
    dati = r.json()["data"]
    assert dati["bank"] == "Intesa Sanpaolo"
    assert dati["bank_data"]["remittance_information"] == ["Stipendio settembre"]

    # Un movimento scritto a mano non ne ha; quello di un altro non si vede.
    a_mano = test_client.post(
        "/api/v1/transactions/",
        json={"merchant": "Bar", "amount": 2.0, "date": str(date.today())},
        headers=intestazioni,
    ).json()["data"]
    r = test_client.get(f"/api/v1/transactions/{a_mano['id']}/bank-data", headers=intestazioni)
    assert r.json()["data"]["bank_data"] is None
    r = test_client.get("/api/v1/transactions/non-esiste/bank-data", headers=intestazioni)
    assert r.status_code == 404


def test_descrizione_raccoglie_i_testi_dei_campi_sconosciuti():
    """Se la banca scrive il beneficiario in un campo che Savy non conosce,
    finisce lo stesso nella descrizione. Il nome e l'IBAN dell'utente, le
    date e i codici no."""
    riga = eb.riga_da_transazione({
        "transaction_amount": {"amount": "250.00", "currency": "EUR"},
        "credit_debit_indicator": "DBIT",
        "status": "BOOK",
        "booking_date": "2026-09-01",
        "value_date": "2026-09-01",
        "entry_reference": "ABC123XYZ",
        "remittance_information": ["BONIFICO DISPOSTO A"],
        "debtor": {"name": "STEFANO UTENTE"},
        "debtor_account": {"iban": "IT00A0000000000000000000001"},
        "debtor_agent": {"bic_fi": "BCITITMM"},
        "bank_transaction_code": {"code": "PMNT", "sub_code": "ICDT"},
        "campo_nuovo": {"testo": ["FAVORE DI MARIO ROSSI", "AFFITTO OTTOBRE"]},
    })
    assert riga.description == (
        "BONIFICO DISPOSTO A · FAVORE DI MARIO ROSSI · AFFITTO OTTOBRE"
    )
