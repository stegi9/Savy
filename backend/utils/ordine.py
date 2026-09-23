"""
L'ordine scelto dall'utente per conti e categorie.
"""
from typing import List, Sequence

from utils.exceptions import SavyException


class OrdineNonValido(SavyException):
    def __init__(self, detail: str):
        super().__init__(detail=detail, status_code=400)


def riordina(elementi: Sequence, ids: List[str]) -> None:
    """
    Assegna `position` agli `elementi` perché quelli in `ids` seguano
    quell'ordine.

    `elementi` sono tutti quelli dell'utente, già nell'ordine attuale; `ids`
    può esserne solo una parte: le categorie di spesa senza quelle di
    entrata, i conti attivi senza gli archiviati. Quelli elencati si
    scambiano i posti che occupavano fra loro e gli altri restano dove sono,
    così riordinare le spese non sposta le entrate.
    """
    if len(set(ids)) != len(ids):
        raise OrdineNonValido("Lo stesso elemento compare più volte")

    per_id = {e.id: e for e in elementi}
    sconosciuti = [i for i in ids if i not in per_id]
    if sconosciuti:
        # Un id di un altro utente finisce qui, come uno inventato.
        raise OrdineNonValido("Elementi non trovati")

    scelti = set(ids)
    nuovi = iter(per_id[i] for i in ids)
    finale = [next(nuovi) if e.id in scelti else e for e in elementi]
    for posizione, e in enumerate(finale):
        e.position = posizione
