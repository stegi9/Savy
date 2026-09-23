"""
L'ordine di conti e categorie scelto dall'utente.

Riordinare è quasi sempre parziale: la dashboard manda i soli conti attivi,
la schermata delle categorie quelle di un tipo solo. Il resto deve restare
dov'era, e nessuno deve poter mescolare le cose di un altro.
"""


def conti(client, headers, archiviati=False):
    r = client.get(
        f"/api/v1/accounts?include_archived={str(archiviati).lower()}", headers=headers
    )
    assert r.status_code == 200, r.text
    return [c["name"] for c in r.json()["accounts"]], r.json()["accounts"]


def crea_conto(client, headers, nome):
    r = client.post("/api/v1/accounts", json={"name": nome}, headers=headers)
    assert r.status_code == 201, r.text
    return r.json()["id"]


def categorie(client, headers, tipo):
    r = client.get(f"/api/v1/categories?type={tipo}", headers=headers)
    assert r.status_code == 200, r.text
    return r.json()


def crea_categoria(client, headers, nome, tipo):
    r = client.post(
        "/api/v1/categories",
        json={"name": nome, "category_type": tipo},
        headers=headers,
    )
    assert r.status_code == 201, r.text
    return r.json()["id"]


class TestOrdineConti:
    def test_i_conti_seguono_l_ordine_scelto(self, test_client, auth_headers):
        conti(test_client, auth_headers)  # crea il conto predefinito
        crea_conto(test_client, auth_headers, "Revolut")
        crea_conto(test_client, auth_headers, "Contanti")
        _, elenco = conti(test_client, auth_headers)
        ids = [c["id"] for c in elenco]

        r = test_client.put(
            "/api/v1/accounts/order", json={"ids": ids[::-1]}, headers=auth_headers
        )
        assert r.status_code == 204, r.text

        nomi, _ = conti(test_client, auth_headers)
        assert nomi == ["Contanti", "Revolut", "Conto principale"]

    def test_gli_archiviati_restano_dove_sono(self, test_client, auth_headers):
        conti(test_client, auth_headers)
        a = crea_conto(test_client, auth_headers, "A")
        crea_conto(test_client, auth_headers, "B")
        test_client.post(f"/api/v1/accounts/{a}/archive", headers=auth_headers)
        _, attivi = conti(test_client, auth_headers)

        r = test_client.put(
            "/api/v1/accounts/order",
            json={"ids": [c["id"] for c in attivi][::-1]},
            headers=auth_headers,
        )
        assert r.status_code == 204, r.text

        nomi, _ = conti(test_client, auth_headers, archiviati=True)
        assert nomi == ["B", "A", "Conto principale"]

    def test_un_conto_altrui_non_si_riordina(self, test_client, utente_a, utente_b):
        _, di_alice = conti(test_client, utente_a)
        r = test_client.put(
            "/api/v1/accounts/order",
            json={"ids": [di_alice[0]["id"]]},
            headers=utente_b,
        )
        assert r.status_code == 400

    def test_lo_stesso_conto_due_volte_non_passa(self, test_client, auth_headers):
        _, elenco = conti(test_client, auth_headers)
        id_ = elenco[0]["id"]
        r = test_client.put(
            "/api/v1/accounts/order", json={"ids": [id_, id_]}, headers=auth_headers
        )
        assert r.status_code == 400


class TestOrdineCategorie:
    def test_le_categorie_seguono_l_ordine_scelto(self, test_client, auth_headers):
        spese = categorie(test_client, auth_headers, "expense")
        ids = [c["id"] for c in spese][::-1]

        r = test_client.put(
            "/api/v1/categories/order", json={"ids": ids}, headers=auth_headers
        )
        assert r.status_code == 204, r.text

        assert [c["id"] for c in categorie(test_client, auth_headers, "expense")] == ids

    def test_riordinare_le_spese_non_sposta_le_entrate(self, test_client, auth_headers):
        crea_categoria(test_client, auth_headers, "Stipendio", "income")
        crea_categoria(test_client, auth_headers, "Regali", "income")
        entrate_prima = [c["id"] for c in categorie(test_client, auth_headers, "income")]
        spese = [c["id"] for c in categorie(test_client, auth_headers, "expense")]

        test_client.put(
            "/api/v1/categories/order", json={"ids": spese[::-1]}, headers=auth_headers
        )

        assert [c["id"] for c in categorie(test_client, auth_headers, "income")] == entrate_prima

    def test_una_nuova_categoria_va_in_fondo(self, test_client, auth_headers):
        spese = [c["id"] for c in categorie(test_client, auth_headers, "expense")]
        test_client.put(
            "/api/v1/categories/order", json={"ids": spese[::-1]}, headers=auth_headers
        )

        nuova = crea_categoria(test_client, auth_headers, "Viaggi", "expense")

        dopo = [c["id"] for c in categorie(test_client, auth_headers, "expense")]
        assert dopo == spese[::-1] + [nuova]

    def test_una_categoria_altrui_non_si_riordina(self, test_client, utente_a, utente_b):
        di_alice = categorie(test_client, utente_a, "expense")
        r = test_client.put(
            "/api/v1/categories/order",
            json={"ids": [di_alice[0]["id"]]},
            headers=utente_b,
        )
        assert r.status_code == 400
