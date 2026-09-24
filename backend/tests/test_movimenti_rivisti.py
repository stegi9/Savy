"""
Movimenti rivisti: l'AI categorizza, l'utente guarda e dice «va bene».

Senza un segno di quello che ha già guardato, chi rivede gli ultimi arrivati
ripassa ogni volta anche quelli controllati il giorno prima.
"""
from datetime import date

API = "/api/v1"


def _conto(client, headers):
    return client.get(f"{API}/accounts", headers=headers).json()["accounts"][0]["id"]


def _importa(client, headers, righe):
    r = client.post(
        f"{API}/transactions/import",
        json={"account_id": _conto(client, headers), "rows": righe},
        headers=headers,
    )
    assert r.status_code == 200, r.text


def _movimenti(client, headers):
    r = client.get(f"{API}/transactions/", headers=headers)
    return {t["merchant"]: t for t in r.json()["data"]["transactions"]}


def _rivedi(client, headers, ids, reviewed=True):
    return client.post(
        f"{API}/transactions/reviewed",
        json={"ids": ids, "reviewed": reviewed},
        headers=headers,
    )


OGGI = str(date.today())
RIGHE = [
    {"date": OGGI, "amount": -62.4, "merchant": "ESSELUNGA"},
    {"date": OGGI, "amount": -19.9, "merchant": "TRENITALIA"},
]


def test_importati_da_rivedere_scritti_a_mano_no(test_client, auth_headers):
    _importa(test_client, auth_headers, RIGHE)
    r = test_client.post(
        f"{API}/transactions/",
        json={"merchant": "Bar", "amount": 2, "date": OGGI, "auto_categorize": False},
        headers=auth_headers,
    )
    assert r.status_code == 200, r.text

    movimenti = _movimenti(test_client, auth_headers)
    assert movimenti["ESSELUNGA"]["reviewed"] is False
    assert movimenti["TRENITALIA"]["reviewed"] is False
    assert movimenti["Bar"]["reviewed"] is True


def test_segnare_visti_e_annullare(test_client, auth_headers):
    _importa(test_client, auth_headers, RIGHE)
    id_esselunga = _movimenti(test_client, auth_headers)["ESSELUNGA"]["id"]

    r = _rivedi(test_client, auth_headers, [id_esselunga])
    assert r.status_code == 200, r.text
    assert r.json()["data"]["updated"] == 1
    movimenti = _movimenti(test_client, auth_headers)
    assert movimenti["ESSELUNGA"]["reviewed"] is True
    assert movimenti["TRENITALIA"]["reviewed"] is False

    _rivedi(test_client, auth_headers, [id_esselunga], reviewed=False)
    assert _movimenti(test_client, auth_headers)["ESSELUNGA"]["reviewed"] is False


def test_salvare_un_movimento_lo_segna_visto(test_client, auth_headers):
    _importa(test_client, auth_headers, RIGHE)
    movimento = _movimenti(test_client, auth_headers)["TRENITALIA"]

    r = test_client.put(
        f"{API}/transactions/{movimento['id']}",
        json={"merchant": "Trenitalia"},
        headers=auth_headers,
    )
    assert r.status_code == 200, r.text
    assert r.json()["data"]["reviewed"] is True


def test_scegliere_la_categoria_lo_segna_visto(test_client, auth_headers):
    _importa(test_client, auth_headers, RIGHE)
    movimento = _movimenti(test_client, auth_headers)["ESSELUNGA"]
    categorie = test_client.get(f"{API}/categories", headers=auth_headers).json()
    elenco = categorie if isinstance(categorie, list) else categorie.get("data", categorie)
    spesa = next(c for c in elenco if (c.get("category_type") or "expense") == "expense")

    r = test_client.patch(
        f"{API}/transactions/{movimento['id']}/category",
        json={"category_id": spesa["id"]},
        headers=auth_headers,
    )
    assert r.status_code == 200, r.text
    assert _movimenti(test_client, auth_headers)["ESSELUNGA"]["reviewed"] is True


def test_non_si_segnano_i_movimenti_di_un_altro(test_client, utente_a, utente_b):
    _importa(test_client, utente_a, RIGHE)
    id_di_a = _movimenti(test_client, utente_a)["ESSELUNGA"]["id"]

    r = _rivedi(test_client, utente_b, [id_di_a])
    assert r.status_code == 200, r.text
    assert r.json()["data"]["updated"] == 0
    assert _movimenti(test_client, utente_a)["ESSELUNGA"]["reviewed"] is False
