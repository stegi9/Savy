"""
Gli errori di validazione, detti in una frase.

FastAPI risponde a un modulo non valido con un 422 il cui `detail` è una
lista di oggetti, in inglese, pensata per chi scrive il client. L'app
invece mostra `detail` all'utente solo quando è una frase: con la lista
ripiegava su «Registrazione non riuscita. Riprova.», e chi aveva scelto una
password senza maiuscola non aveva modo di saperlo.

Qui la lista diventa una frase in italiano, la prima che serve correggere.
La lista resta accanto, in `errors`, per chi deve fare il debug.
"""
from typing import Any, Dict, List

# Come si chiamano i campi per chi li compila, e se il nome è femminile:
# «la password è obbligatoria», «il nome è obbligatorio».
NOMI = {
    "password": ("La password", True),
    "new_password": ("La password", True),
    "email": ("L'email", True),
    "full_name": ("Il nome", False),
    "name": ("Il nome", False),
    "merchant": ("La descrizione", True),
    "amount": ("L'importo", False),
    "date": ("La data", True),
}


def _nome(errore: Dict[str, Any]):
    campo = next(
        (str(p) for p in reversed(errore.get("loc") or ()) if isinstance(p, str)),
        "",
    )
    return NOMI.get(campo, (f"Il campo «{campo}»" if campo else "Un campo", False))


def frase(errori: List[Dict[str, Any]]) -> str:
    """La frase da mostrare per il primo errore della lista."""
    if not errori:
        return "Alcuni dati non sono validi. Controlla e riprova."

    errore = errori[0]
    tipo = str(errore.get("type") or "")
    contesto = errore.get("ctx") or {}
    nome, femminile = _nome(errore)
    o = "a" if femminile else "o"

    # I messaggi dei nostri validatori sono già scritti per l'utente:
    # Pydantic ci antepone solo «Value error, ».
    if tipo == "value_error":
        messaggio = str(errore.get("msg") or "")
        return messaggio.removeprefix("Value error, ").strip() or f"{nome} non è valid{o}."

    if tipo == "missing":
        return f"{nome} è obbligatori{o}."
    if tipo == "string_too_short":
        minimo = contesto.get("min_length")
        return (
            f"{nome} deve avere almeno {minimo} caratteri."
            if minimo
            else f"{nome} è troppo cort{o}."
        )
    if tipo == "string_too_long":
        massimo = contesto.get("max_length")
        return (
            f"{nome} può avere al massimo {massimo} caratteri."
            if massimo
            else f"{nome} è troppo lung{o}."
        )
    return f"{nome} non è valid{o}."
