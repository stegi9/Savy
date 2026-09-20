"""
Che i dati di uno non si leggano con il token di un altro.

È la classe di errore più costosa di Savy: qui dentro ci sono movimenti
bancari, e un endpoint che cerca una riga per identificativo senza filtrare
anche per proprietario la consegna a chiunque ne indovini l'id. Nessuno
scanner di sicurezza trova questo genere di bug, perché per accorgersene
bisogna sapere che due identificativi appartengono a persone diverse:
serve un test che glielo dica.

La forma è sempre la stessa. Alice crea qualcosa, Bruno prova a leggerlo,
modificarlo e cancellarlo con il proprio token, che è valido. Quello che
si pretende è che la richiesta venga respinta e che nel corpo della
risposta non ci sia niente di Alice.

Vanno bene sia 404 sia 403, e la differenza merita una parola. Il 404 è
preferibile: rispondere «esiste ma non è tuo» conferma a Bruno che
quell'identificativo appartiene a qualcuno. Savy oggi usa l'uno o l'altro
a seconda dell'endpoint, e la cosa non è stata uniformata perché gli
identificativi sono UUID casuali: senza un elenco da cui pescarli, la
conferma non porta da nessuna parte. Se un giorno un identificativo
dovesse diventare indovinabile, questa distinzione tornerebbe a contare e
la scelta andrebbe rifatta.

In fondo al file c'è un test diverso dagli altri: percorre le rotte
registrate nell'applicazione e pretende che ogni endpoint con un
identificativo nel percorso sia elencato qui. Senza, questa suite
coprirebbe per sempre gli endpoint di oggi, e il primo aggiunto domani
passerebbe senza che nessuno se ne accorga.
"""
import re
from datetime import date, datetime, timedelta

import pytest

from models.bank import BankAccountLink, BankAuthRequest, BankConnection
from models.user import User


# ---------------------------------------------------------------------------
# Creazione delle risorse, sempre come Alice
# ---------------------------------------------------------------------------


def _id_utente(db, etichetta: str) -> str:
    utente = db.query(User).filter(User.email == f"{etichetta}@example.com").first()
    assert utente is not None, f"utente {etichetta} non registrato"
    return utente.id


def conto(client, headers, nome="Conto di Alice") -> str:
    r = client.post(
        "/api/v1/accounts",
        json={"name": nome, "account_type": "checking", "initial_balance": 100.0},
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()["id"]


def categoria(client, headers, nome="Spesa di Alice") -> str:
    r = client.post(
        "/api/v1/categories",
        json={
            "name": nome,
            "icon": "shopping_cart",
            "color": "#123456",
            "category_type": "expense",
        },
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()["id"]


def bolletta(client, headers) -> str:
    r = client.post(
        "/api/v1/bills",
        json={
            "name": "Luce di Alice",
            "amount": 42.0,
            "due_day": 15,
            "category": "utilities",
        },
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()["id"]


def regola(client, headers, categoria_id) -> str:
    r = client.post(
        "/api/v1/rules",
        json={"merchant_pattern": "supermercato di alice", "category_id": categoria_id},
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()["id"]


def movimento(client, headers, conto_id) -> str:
    r = client.post(
        "/api/v1/transactions/",
        json={
            "merchant": "Spesa di Alice",
            "amount": 25.0,
            "transaction_type": "expense",
            "date": str(date.today()),
            "auto_categorize": False,
            "account_id": conto_id,
        },
        headers=headers,
    )
    assert r.status_code == 200, r.text
    return r.json()["data"]["id"]


def collegamento_banca(db, utente_id, conto_id=None):
    """
    Una connessione bancaria, scritta a mano nel database.

    Passare dall'API richiederebbe l'Enable Banking finto di test_bank e un
    giro di autorizzazione completo: qui interessa solo che le righe
    esistano e appartengano a qualcuno.
    """
    connessione = BankConnection(
        user_id=utente_id,
        session_id="sessione-di-prova",
        aspsp_name="Banca di Prova",
        aspsp_country="IT",
        valid_until=datetime.utcnow() + timedelta(days=80),
    )
    db.add(connessione)
    db.flush()
    link = BankAccountLink(
        connection_id=connessione.id,
        user_id=utente_id,
        account_id=conto_id,
        name="Conto corrente",
        uid="uid-di-prova",
    )
    db.add(link)
    db.commit()
    return connessione.id, link.id


# ---------------------------------------------------------------------------
# Gli endpoint con un identificativo nel percorso
# ---------------------------------------------------------------------------

# Ogni voce: metodo, percorso con {id}, corpo da mandare. L'elenco viene
# confrontato con le rotte vere dell'applicazione dal test in fondo al file.
PROTETTI = [
    ("PUT", "/api/v1/accounts/{id}", {"name": "Rubato"}),
    ("POST", "/api/v1/accounts/{id}/archive", None),
    ("DELETE", "/api/v1/accounts/{id}", None),
    ("GET", "/api/v1/bills/{id}", None),
    # Il corpo è completo di proposito: l'endpoint valida prima di
    # controllare il proprietario, e un corpo parziale si fermerebbe a un
    # 422 senza mai arrivare alla verifica che interessa qui.
    (
        "PUT",
        "/api/v1/bills/{id}",
        {"name": "Rubata", "amount": 1.0, "due_day": 1, "category": "other"},
    ),
    ("DELETE", "/api/v1/bills/{id}", None),
    ("PUT", "/api/v1/categories/{id}", {"name": "Rubata"}),
    ("DELETE", "/api/v1/categories/{id}", None),
    ("DELETE", "/api/v1/rules/{id}", None),
    ("PATCH", "/api/v1/transactions/{id}/category", {"category_id": "qualunque"}),
    ("PUT", "/api/v1/transactions/{id}", {"merchant": "Rubato"}),
    ("DELETE", "/api/v1/transactions/{id}", None),
    ("PUT", "/api/v1/bank/links/{id}", {"account_id": None}),
    ("DELETE", "/api/v1/bank/connections/{id}", None),
    ("GET", "/api/v1/bank/auth/{id}", None),
    ("DELETE", "/api/v1/auth/sessions/{id}", None),
]

IDENTIFICATORI = [f"{metodo} {percorso}" for metodo, percorso, _ in PROTETTI]


@pytest.fixture
def risorse(test_client, db_session, utente_a):
    """Tutto quello che Alice possiede, indicizzato per forma del percorso."""
    conto_id = conto(test_client, utente_a)
    categoria_id = categoria(test_client, utente_a)
    alice = _id_utente(db_session, "alice")
    connessione_id, link_id = collegamento_banca(db_session, alice, conto_id)

    db_session.add(
        BankAuthRequest(
            state="stato-di-alice",
            user_id=alice,
            aspsp_name="Banca di Prova",
            aspsp_country="IT",
        )
    )
    db_session.commit()

    sessioni = test_client.get("/api/v1/auth/sessions", headers=utente_a)
    assert sessioni.status_code == 200, sessioni.text
    elenco = sessioni.json()
    sessione_id = elenco[0]["id"] if elenco else "nessuna-sessione"

    return {
        "/api/v1/accounts/{id}": conto_id,
        "/api/v1/accounts/{id}/archive": conto_id,
        "/api/v1/bills/{id}": bolletta(test_client, utente_a),
        "/api/v1/categories/{id}": categoria_id,
        "/api/v1/rules/{id}": regola(test_client, utente_a, categoria_id),
        "/api/v1/transactions/{id}": movimento(test_client, utente_a, conto_id),
        "/api/v1/transactions/{id}/category": movimento(test_client, utente_a, conto_id),
        "/api/v1/bank/links/{id}": link_id,
        "/api/v1/bank/connections/{id}": connessione_id,
        "/api/v1/bank/auth/{id}": "stato-di-alice",
        "/api/v1/auth/sessions/{id}": sessione_id,
    }


class TestAccessoIncrociato:
    """Bruno, autenticato come sé stesso, contro le cose di Alice."""

    @pytest.mark.parametrize("metodo,percorso,corpo", PROTETTI, ids=IDENTIFICATORI)
    def test_un_estraneo_non_tocca_le_risorse_altrui(
        self, test_client, risorse, utente_b, metodo, percorso, corpo
    ):
        url = percorso.format(id=risorse[percorso])
        r = test_client.request(metodo, url, json=corpo, headers=utente_b)

        assert r.status_code in (403, 404), (
            f"{metodo} {percorso} ha risposto {r.status_code} al token di un "
            f"altro utente: questa risorsa è raggiungibile da chi non la "
            f"possiede.\n{r.text[:300]}"
        )
        assert "Alice" not in r.text, (
            f"{metodo} {percorso} ha respinto Bruno con {r.status_code}, ma "
            f"nella risposta ci sono dati di Alice:\n{r.text[:300]}"
        )

    def test_le_cose_di_alice_restano_raggiungibili_da_alice(
        self, test_client, risorse, utente_a
    ):
        """
        Il controesempio del test sopra.

        Un endpoint rotto che rispondesse 404 a tutti passerebbe la verifica
        precedente senza funzionare: qui si controlla che il proprietario,
        invece, ci arrivi davvero.
        """
        r = test_client.get(
            f"/api/v1/bills/{risorse['/api/v1/bills/{id}']}", headers=utente_a
        )
        assert r.status_code == 200, r.text

    def test_bruno_non_vede_i_movimenti_di_alice(self, test_client, risorse, utente_b):
        r = test_client.get("/api/v1/transactions/", headers=utente_b)
        assert r.status_code == 200, r.text
        movimenti = r.json()["data"]["transactions"]
        assert movimenti == [], "l'elenco dei movimenti mostra righe di un altro utente"

    def test_bruno_non_vede_le_banche_di_alice(self, test_client, risorse, utente_b):
        r = test_client.get("/api/v1/bank/connections", headers=utente_b)
        assert r.status_code == 200, r.text
        assert r.json()["connections"] == [], "le connessioni bancarie non sono per utente"

    def test_bruno_non_vede_i_conti_di_alice(self, test_client, risorse, utente_b):
        r = test_client.get("/api/v1/accounts", headers=utente_b)
        assert r.status_code == 200, r.text
        nomi = [c["name"] for c in r.json()["accounts"]]
        assert "Conto di Alice" not in nomi, f"Bruno vede i conti di Alice: {nomi}"


class TestRiferimentiIncrociati:
    """
    Identificativi altrui passati nel corpo, non nel percorso.

    Più insidiosi dei primi: l'endpoint appartiene legittimamente a Bruno,
    ma il dato che gli si dà dentro è di Alice. Se il controllo di
    proprietà guarda solo il percorso, qui passa.
    """

    def test_non_si_scrive_un_movimento_sul_conto_di_un_altro(
        self, test_client, risorse, utente_a, utente_b
    ):
        conto_di_alice = risorse["/api/v1/accounts/{id}"]

        def saldo():
            conti = test_client.get("/api/v1/accounts", headers=utente_a).json()
            return next(
                c["current_balance"]
                for c in conti["accounts"]
                if c["id"] == conto_di_alice
            )

        prima = saldo()
        r = test_client.post(
            "/api/v1/transactions/",
            json={
                "merchant": "Bonifico ostile",
                "amount": 999.0,
                "transaction_type": "expense",
                "date": str(date.today()),
                "auto_categorize": False,
                "account_id": conto_di_alice,
            },
            headers=utente_b,
        )
        assert r.status_code in (403, 404), (
            f"Bruno ha scritto un movimento sul conto di Alice ({r.status_code})"
        )

        # Il codice di rifiuto da solo non basta: quello che conta è che il
        # saldo di Alice sia rimasto dov'era.
        assert saldo() == prima, (
            f"il saldo del conto di Alice è passato da {prima} a {saldo()} "
            f"dopo un tentativo respinto"
        )

    def test_non_si_crea_una_regola_su_una_categoria_altrui(
        self, test_client, risorse, utente_b
    ):
        r = test_client.post(
            "/api/v1/rules",
            json={
                "merchant_pattern": "qualcosa",
                "category_id": risorse["/api/v1/categories/{id}"],
            },
            headers=utente_b,
        )
        assert r.status_code in (403, 404), (
            f"Bruno ha creato una regola sulla categoria di Alice ({r.status_code})"
        )

    def test_non_si_dirotta_un_conto_bancario_su_un_conto_altrui(
        self, test_client, db_session, risorse, utente_b
    ):
        """
        Bruno ha una sua connessione bancaria e prova ad abbinarla al conto
        di Alice: i movimenti della sua banca finirebbero nel bilancio di
        lei, e lei se li vedrebbe comparire senza sapere da dove.
        """
        bruno = _id_utente(db_session, "bruno")
        _, link_di_bruno = collegamento_banca(db_session, bruno)

        r = test_client.put(
            f"/api/v1/bank/links/{link_di_bruno}",
            json={"account_id": risorse["/api/v1/accounts/{id}"]},
            headers=utente_b,
        )
        assert r.status_code in (403, 404), (
            f"Bruno ha abbinato la sua banca al conto di Alice ({r.status_code})"
        )

    def test_non_si_importa_un_estratto_conto_su_un_conto_altrui(
        self, test_client, risorse, utente_b
    ):
        r = test_client.post(
            "/api/v1/transactions/import",
            json={
                "account_id": risorse["/api/v1/accounts/{id}"],
                "rows": [
                    {
                        "date": str(date.today()),
                        "amount": -10.0,
                        "merchant": "Riga ostile",
                    }
                ],
            },
            headers=utente_b,
        )
        assert r.status_code in (403, 404), (
            f"Bruno ha importato righe sul conto di Alice ({r.status_code})"
        )


class TestSenzaToken:
    """Nessun endpoint con dati dentro deve rispondere a chi non è entrato."""

    @pytest.mark.parametrize("metodo,percorso,corpo", PROTETTI, ids=IDENTIFICATORI)
    def test_serve_un_token(self, test_client, risorse, metodo, percorso, corpo):
        url = percorso.format(id=risorse[percorso])
        r = test_client.request(metodo, url, json=corpo)
        assert r.status_code == 401, (
            f"{metodo} {percorso} ha risposto {r.status_code} senza alcun token"
        )

    def test_un_token_inventato_non_vale(self, test_client):
        r = test_client.get(
            "/api/v1/accounts", headers={"Authorization": "Bearer non.e.un.token"}
        )
        assert r.status_code == 401

    def test_il_refresh_token_non_apre_le_porte_dell_access_token(self, test_client):
        """
        Un refresh token vive trenta giorni contro le ventiquattro ore di un
        access token: accettarlo dove si aspetta un access token ne
        allungherebbe la portata senza motivo. `decode_access_token_verbose`
        controlla il campo `type`, e questo test è la ragione per cui quel
        controllo non va tolto.
        """
        r = test_client.post(
            "/api/v1/auth/register",
            json={
                "email": "carla@example.com",
                "password": "TestPass123!",
                "full_name": "Carla",
            },
        )
        assert r.status_code == 201, r.text
        refresh = r.json().get("refresh_token")
        assert refresh, "la registrazione non ha restituito un refresh token"

        risposta = test_client.get(
            "/api/v1/accounts", headers={"Authorization": f"Bearer {refresh}"}
        )
        assert risposta.status_code == 401


class TestCoperturaDegliEndpoint:
    """
    Il guardiano: nessun endpoint con identificativo resta senza test.

    È l'unico test del file che parla dell'applicazione invece che dei
    dati, ed è quello che fa durare gli altri nel tempo. Aggiungere domani
    una rotta `/api/v1/qualcosa/{id}` senza una riga in PROTETTI fa fallire
    la CI, con scritto cosa manca.
    """

    # Rotte con un parametro nel percorso che però non identificano la
    # risorsa di un utente, e per cui l'accesso incrociato non ha senso.
    ESENTI = {
        # La banca rimanda qui un browser qualunque, senza sessione: è il
        # motivo per cui l'endpoint non chiede un token. Il codice che
        # riceve non apre niente da solo, senza la chiave privata che sta
        # sul dispositivo dell'utente e che il server non ha mai visto.
        "/api/v1/bank/callback",
    }

    def test_ogni_endpoint_con_identificativo_e_coperto(self, test_client):
        coperti = {percorso for _, percorso, _ in PROTETTI}
        mancanti = []

        for rotta in test_client.app.routes:
            percorso = getattr(rotta, "path", "")
            if "{" not in percorso or percorso in self.ESENTI:
                continue
            if not percorso.startswith("/api/v1/"):
                continue
            # Il nome del parametro non conta, conta la forma della rotta.
            normalizzato = re.sub(r"\{[^}]+\}", "{id}", percorso)
            if normalizzato in coperti:
                continue
            for metodo in getattr(rotta, "methods", set()) - {"HEAD", "OPTIONS"}:
                mancanti.append(f"{metodo} {percorso}")

        assert not mancanti, (
            "Questi endpoint hanno un identificativo nel percorso e nessun "
            "test di accesso incrociato. Aggiungili a PROTETTI in "
            "tests/test_autorizzazione.py, oppure a ESENTI se davvero non "
            "identificano la risorsa di un utente:\n  "
            + "\n  ".join(sorted(mancanti))
        )
