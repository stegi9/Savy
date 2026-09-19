"""
Client unificato verso i fornitori di AI.

Tre dialetti coprono tutti i servizi supportati: quello di OpenAI, adottato
anche da OpenRouter, Groq, Mistral e Ollama; quello di Google Gemini; quello
di Anthropic. Il resto del backend non sa quale sia in uso: chiama `chat()`
e riceve testo.
"""
import json
from dataclasses import dataclass, field
from typing import Any, Dict, List, Optional

import httpx
import structlog

from services.ai.credentials import AiCredentials

logger = structlog.get_logger()

# Le richieste AI possono essere lente, ma non devono tenere occupato un
# worker all'infinito: oltre questa soglia è più utile un errore chiaro.
TIMEOUT = httpx.Timeout(connect=10.0, read=60.0, write=10.0, pool=10.0)


class AiError(Exception):
    """
    Errore di una chiamata AI, con un messaggio già leggibile dall'utente.

    `retryable` distingue un problema momentaneo (limite di frequenza, servizio
    non raggiungibile) da uno che richiede un intervento dell'utente (chiave
    sbagliata, credito esaurito): l'interfaccia può proporre "riprova" solo
    nel primo caso.
    """

    def __init__(self, message: str, *, retryable: bool = False):
        super().__init__(message)
        self.message = message
        self.retryable = retryable
        # Il codice HTTP del fornitore, quando l'errore viene da lì.
        self.status: Optional[int] = None


def _headers(creds: AiCredentials) -> Dict[str, str]:
    """Intestazioni di autenticazione, diverse per ciascun dialetto."""
    dialect = creds.provider.dialect
    if dialect == "gemini":
        return {"x-goog-api-key": creds.api_key or "", "Content-Type": "application/json"}
    if dialect == "anthropic":
        return {
            "x-api-key": creds.api_key or "",
            "anthropic-version": "2023-06-01",
            "Content-Type": "application/json",
        }
    headers = {"Content-Type": "application/json"}
    if creds.api_key:
        headers["Authorization"] = f"Bearer {creds.api_key}"
    return headers


def _build_request(
    creds: AiCredentials,
    system: str,
    user: str,
    max_tokens: int,
    temperature: float,
) -> tuple[str, Dict[str, Any]]:
    """Traduce la coppia (istruzioni, domanda) nel formato del fornitore."""
    dialect = creds.provider.dialect

    if dialect == "gemini":
        # Gemini tiene le istruzioni di sistema in un campo separato invece
        # che fra i messaggi.
        url = f"{creds.base_url}/models/{creds.model}:generateContent"
        payload = {
            "system_instruction": {"parts": [{"text": system}]},
            "contents": [{"role": "user", "parts": [{"text": user}]}],
            "generationConfig": {
                "temperature": temperature,
                "maxOutputTokens": max_tokens,
                "responseMimeType": "application/json",
            },
        }
        return url, payload

    if dialect == "anthropic":
        url = f"{creds.base_url}/messages"
        payload = {
            "model": creds.model,
            "system": system,
            "messages": [{"role": "user", "content": user}],
            "max_tokens": max_tokens,
            "temperature": temperature,
        }
        return url, payload

    # Dialetto OpenAI
    url = f"{creds.base_url}/chat/completions"
    payload = {
        "model": creds.model,
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": user},
        ],
        "max_tokens": max_tokens,
        "temperature": temperature,
    }
    return url, payload


def _extract_text(creds: AiCredentials, data: Dict[str, Any]) -> str:
    """Estrae il testo dalla risposta, qualunque sia la forma del fornitore."""
    dialect = creds.provider.dialect
    try:
        if dialect == "gemini":
            parts = data["candidates"][0]["content"]["parts"]
            return "".join(part.get("text", "") for part in parts)
        if dialect == "anthropic":
            blocks = data["content"]
            return "".join(b.get("text", "") for b in blocks if b.get("type") == "text")
        return data["choices"][0]["message"]["content"] or ""
    except (KeyError, IndexError, TypeError) as exc:
        # Non registriamo il corpo della risposta: alcuni fornitori vi
        # riportano parte della richiesta, e non vogliamo rischiare di
        # scrivere nei log qualcosa che riguarda l'utente.
        logger.warning(
            "ai_response_unexpected_shape",
            provider=creds.provider.id,
            missing=str(exc),
        )
        raise AiError(
            "Il servizio AI ha risposto in un formato inatteso. "
            "Se il problema persiste, prova a scegliere un altro modello."
        )


def _explain_http_error(creds: AiCredentials, response: httpx.Response) -> AiError:
    """
    Traduce un codice di errore in una frase che dice cosa fare.

    È la parte che più incide sull'esperienza: davanti a un 401 l'utente deve
    capire che la chiave è sbagliata, non leggere "errore 401".
    """
    label = creds.provider.label
    status = response.status_code

    if status in (401, 403):
        return AiError(
            f"La chiave {label} non è stata accettata. Controlla di averla "
            f"copiata per intero e che non sia stata revocata."
        )
    if status == 404:
        return AiError(
            f"Il modello «{creds.model}» non esiste su {label}, o la tua chiave "
            f"non vi ha accesso. Scegline un altro nelle impostazioni."
        )
    if status == 429:
        return AiError(
            f"Hai raggiunto il limite di richieste di {label}. "
            f"Attendi qualche minuto e riprova.",
            retryable=True,
        )
    if status == 402:
        return AiError(
            f"Il credito del tuo account {label} è esaurito. "
            f"Ricaricalo oppure passa a un fornitore con piano gratuito."
        )
    if status >= 500:
        return AiError(
            f"{label} non sta rispondendo in questo momento. Riprova fra poco.",
            retryable=True,
        )
    # Per gli altri casi si prova a riportare il messaggio del fornitore, che
    # di solito è già in una forma comprensibile.
    detail = ""
    try:
        body = response.json()
        detail = (
            body.get("error", {}).get("message")
            if isinstance(body.get("error"), dict)
            else body.get("error") or body.get("message") or ""
        )
    except Exception:
        detail = ""
    return AiError(f"{label} ha rifiutato la richiesta{': ' + detail if detail else '.'}")


async def _post(creds: AiCredentials, url: str, payload: Dict[str, Any]) -> Dict[str, Any]:
    """Invia la richiesta e restituisce il corpo, o un AiError leggibile."""
    # Si registra il fornitore e il modello, mai la chiave né il contenuto.
    logger.info("ai_request", provider=creds.provider.id, model=creds.model)

    try:
        async with httpx.AsyncClient(timeout=TIMEOUT) as http:
            response = await http.post(url, headers=_headers(creds), json=payload)
    except httpx.ConnectError:
        if creds.provider.id == "ollama":
            raise AiError(
                "Non riesco a raggiungere Ollama. Verifica che sia in esecuzione "
                "e che l'indirizzo nelle impostazioni sia corretto."
            )
        raise AiError(
            f"Non riesco a raggiungere {creds.provider.label}. Controlla la "
            f"connessione e riprova.",
            retryable=True,
        )
    except httpx.TimeoutException:
        raise AiError(
            f"{creds.provider.label} ha impiegato troppo tempo a rispondere. "
            f"Riprova, oppure scegli un modello più veloce.",
            retryable=True,
        )

    if response.status_code >= 400:
        logger.warning(
            "ai_request_failed",
            provider=creds.provider.id,
            model=creds.model,
            status=response.status_code,
        )
        errore = _explain_http_error(creds, response)
        errore.status = response.status_code
        raise errore

    try:
        return response.json()
    except ValueError:
        raise AiError("Il servizio AI ha risposto in un formato inatteso.")


async def chat(
    creds: AiCredentials,
    system: str,
    user: str,
    *,
    max_tokens: int = 1024,
    temperature: float = 0.7,
    json_mode: bool = True,
) -> str:
    """
    Invia una richiesta al fornitore scelto dall'utente e restituisce il testo.

    Solleva AiError con un messaggio già presentabile in caso di problema.
    Con `json_mode` falso Gemini risponde in testo libero invece che in JSON.
    """
    url, payload = _build_request(creds, system, user, max_tokens, temperature)
    if not json_mode and creds.provider.dialect == "gemini":
        payload["generationConfig"].pop("responseMimeType", None)
    return _extract_text(creds, await _post(creds, url, payload))


# ============================================================================
# CONVERSAZIONI CON STRUMENTI
# ============================================================================
#
# Il coach è un agente: il modello chiede i dati che gli servono chiamando
# degli strumenti, e il backend glieli restituisce. I tre dialetti descrivono
# strumenti, chiamate e risultati in tre modi diversi; qui i messaggi hanno
# una forma sola, e la traduzione avviene all'invio e alla ricezione.
#
# Forma dei messaggi:
#   {"role": "user", "content": str}
#   {"role": "assistant", "content": str, "tool_calls": [ToolCall], "raw": ...}
#   {"role": "tool", "tool_call_id": str, "name": str, "content": str}
# `raw` conserva la risposta originale del fornitore, che va rimandata così
# com'è: Gemini, per esempio, vi allega una firma del ragionamento senza la
# quale rifiuta il passo successivo.


@dataclass
class ToolCall:
    id: str
    name: str
    arguments: Dict[str, Any]


@dataclass
class AiTurn:
    """Una risposta del modello: testo, strumenti da chiamare, o entrambi."""

    text: str
    tool_calls: List[ToolCall] = field(default_factory=list)
    raw: Any = None


def _schema_gemini(schema: Dict[str, Any]) -> Dict[str, Any]:
    """Gemini accetta un sottoinsieme di JSON Schema: si tolgono le chiavi in più."""
    permesse = {"type", "description", "properties", "required", "items", "enum", "format"}
    pulito = {k: v for k, v in schema.items() if k in permesse}
    if "properties" in pulito:
        pulito["properties"] = {k: _schema_gemini(v) for k, v in pulito["properties"].items()}
    if "items" in pulito:
        pulito["items"] = _schema_gemini(pulito["items"])
    return pulito


def _gemini_request(creds, system, messages, tools, max_tokens, temperature):
    contents: List[Dict[str, Any]] = []
    risultati_aperti = False
    for m in messages:
        if m["role"] == "tool":
            parte = {
                "functionResponse": {"name": m["name"], "response": {"risultato": m["content"]}}
            }
            # I risultati di più chiamate dello stesso passo vanno in un turno solo.
            if risultati_aperti:
                contents[-1]["parts"].append(parte)
            else:
                contents.append({"role": "user", "parts": [parte]})
            risultati_aperti = True
            continue
        risultati_aperti = False
        if m["role"] == "user":
            contents.append({"role": "user", "parts": [{"text": m["content"]}]})
        else:
            parti = m.get("raw") or [{"text": m.get("content") or ""}]
            contents.append({"role": "model", "parts": parti})

    payload: Dict[str, Any] = {
        "system_instruction": {"parts": [{"text": system}]},
        "contents": contents,
        "generationConfig": {"temperature": temperature, "maxOutputTokens": max_tokens},
    }
    if tools:
        payload["tools"] = [{
            "functionDeclarations": [
                {
                    "name": t["name"],
                    "description": t["description"],
                    "parameters": _schema_gemini(t["parameters"]),
                }
                for t in tools
            ]
        }]
    return f"{creds.base_url}/models/{creds.model}:generateContent", payload


def _anthropic_request(creds, system, messages, tools, max_tokens, temperature):
    msgs: List[Dict[str, Any]] = []
    for m in messages:
        if m["role"] == "user":
            msgs.append({"role": "user", "content": m["content"]})
        elif m["role"] == "assistant":
            blocchi = m.get("raw") or [{"type": "text", "text": m.get("content") or ""}]
            msgs.append({"role": "assistant", "content": blocchi})
        else:
            blocco = {
                "type": "tool_result",
                "tool_use_id": m["tool_call_id"],
                "content": m["content"],
            }
            # Anthropic vuole tutti i risultati di un passo in un solo messaggio.
            if msgs and msgs[-1]["role"] == "user" and isinstance(msgs[-1]["content"], list):
                msgs[-1]["content"].append(blocco)
            else:
                msgs.append({"role": "user", "content": [blocco]})
    payload: Dict[str, Any] = {
        "model": creds.model,
        "system": system,
        "messages": msgs,
        "max_tokens": max_tokens,
        "temperature": temperature,
    }
    if tools:
        payload["tools"] = [
            {"name": t["name"], "description": t["description"], "input_schema": t["parameters"]}
            for t in tools
        ]
    return f"{creds.base_url}/messages", payload


def _openai_request(creds, system, messages, tools, max_tokens, temperature):
    msgs: List[Dict[str, Any]] = [{"role": "system", "content": system}]
    for m in messages:
        if m["role"] == "user":
            msgs.append({"role": "user", "content": m["content"]})
        elif m["role"] == "assistant":
            voce: Dict[str, Any] = {"role": "assistant", "content": m.get("content") or None}
            if m.get("tool_calls"):
                voce["tool_calls"] = [
                    {
                        "id": c.id,
                        "type": "function",
                        "function": {"name": c.name, "arguments": json.dumps(c.arguments)},
                    }
                    for c in m["tool_calls"]
                ]
            msgs.append(voce)
        else:
            msgs.append(
                {"role": "tool", "tool_call_id": m["tool_call_id"], "content": m["content"]}
            )
    payload: Dict[str, Any] = {
        "model": creds.model,
        "messages": msgs,
        "max_tokens": max_tokens,
        "temperature": temperature,
    }
    if tools:
        payload["tools"] = [
            {
                "type": "function",
                "function": {
                    "name": t["name"],
                    "description": t["description"],
                    "parameters": t["parameters"],
                },
            }
            for t in tools
        ]
    return f"{creds.base_url}/chat/completions", payload


_COSTRUTTORI = {
    "gemini": _gemini_request,
    "anthropic": _anthropic_request,
    "openai": _openai_request,
}


def _argomenti(valore: Any) -> Dict[str, Any]:
    """Gli argomenti di una chiamata: un oggetto, o una stringa JSON che lo contiene."""
    if isinstance(valore, dict):
        return valore
    if isinstance(valore, str) and valore.strip():
        try:
            decodificato = json.loads(valore)
        except json.JSONDecodeError:
            return {}
        return decodificato if isinstance(decodificato, dict) else {}
    return {}


def _parse_tools_response(creds: AiCredentials, data: Dict[str, Any]) -> AiTurn:
    dialect = creds.provider.dialect
    try:
        if dialect == "gemini":
            parti = data["candidates"][0].get("content", {}).get("parts", [])
            testo = "".join(p.get("text", "") for p in parti if not p.get("thought"))
            chiamate = [
                ToolCall(
                    id=f"{p['functionCall']['name']}-{i}",
                    name=p["functionCall"]["name"],
                    arguments=_argomenti(p["functionCall"].get("args")),
                )
                for i, p in enumerate(parti)
                if "functionCall" in p
            ]
            return AiTurn(text=testo, tool_calls=chiamate, raw=parti)
        if dialect == "anthropic":
            blocchi = data["content"]
            testo = "".join(b.get("text", "") for b in blocchi if b.get("type") == "text")
            chiamate = [
                ToolCall(id=b["id"], name=b["name"], arguments=_argomenti(b.get("input")))
                for b in blocchi
                if b.get("type") == "tool_use"
            ]
            return AiTurn(text=testo, tool_calls=chiamate, raw=blocchi)
        messaggio = data["choices"][0]["message"]
        chiamate = [
            ToolCall(
                id=c["id"],
                name=c["function"]["name"],
                arguments=_argomenti(c["function"].get("arguments")),
            )
            for c in (messaggio.get("tool_calls") or [])
        ]
        return AiTurn(text=messaggio.get("content") or "", tool_calls=chiamate)
    except (KeyError, IndexError, TypeError) as exc:
        logger.warning(
            "ai_response_unexpected_shape", provider=creds.provider.id, missing=str(exc)
        )
        raise AiError(
            "Il servizio AI ha risposto in un formato inatteso. "
            "Se il problema persiste, prova a scegliere un altro modello."
        )


async def chat_tools(
    creds: AiCredentials,
    system: str,
    messages: List[Dict[str, Any]],
    tools: List[Dict[str, Any]],
    *,
    max_tokens: int = 1500,
    temperature: float = 0.3,
) -> AiTurn:
    """
    Un passo di conversazione in cui il modello può chiedere di usare strumenti.

    `tools` è un elenco di {"name", "description", "parameters"}, con i
    parametri in JSON Schema. Un modello che non supporta gli strumenti fa
    rispondere il fornitore con un errore 400: chi chiama lo riconosce da
    `AiError.status` e può ripiegare su una richiesta senza strumenti.
    """
    costruttore = _COSTRUTTORI.get(creds.provider.dialect, _openai_request)
    url, payload = costruttore(creds, system, messages, tools, max_tokens, temperature)
    return _parse_tools_response(creds, await _post(creds, url, payload))


async def chat_json(
    creds: AiCredentials,
    system: str,
    user: str,
    *,
    max_tokens: int = 1024,
    temperature: float = 0.7,
) -> Dict[str, Any]:
    """
    Come `chat`, ma si aspetta un oggetto JSON e lo restituisce già decodificato.

    I modelli tendono a racchiudere il JSON in un blocco di codice markdown
    nonostante le istruzioni contrarie: la ripulitura è fatta qui, una volta
    sola, invece che in ogni punto di chiamata.
    """
    raw = await chat(
        creds, system, user, max_tokens=max_tokens, temperature=temperature
    )
    text = raw.strip()

    if text.startswith("```"):
        # Toglie la prima riga (``` o ```json) e l'eventuale chiusura finale.
        text = text.split("\n", 1)[-1] if "\n" in text else ""
        if text.rstrip().endswith("```"):
            text = text.rstrip()[:-3]
        text = text.strip()

    try:
        parsed = json.loads(text)
    except json.JSONDecodeError:
        # Ultimo tentativo: isolare il primo oggetto JSON nel testo, nel caso
        # il modello abbia aggiunto una frase di accompagnamento.
        start, end = text.find("{"), text.rfind("}")
        if start != -1 and end > start:
            try:
                parsed = json.loads(text[start : end + 1])
            except json.JSONDecodeError:
                raise AiError(
                    "Il modello non ha risposto nel formato richiesto. "
                    "Riprova, oppure scegli un modello più capace."
                )
        else:
            raise AiError(
                "Il modello non ha risposto nel formato richiesto. "
                "Riprova, oppure scegli un modello più capace."
            )

    if not isinstance(parsed, dict):
        raise AiError("Il modello ha risposto con un formato non previsto.")
    return parsed


async def list_models(creds: AiCredentials) -> List[str]:
    """
    Elenca i modelli disponibili per quella chiave.

    Serve alla schermata impostazioni per proporre una scelta reale invece di
    un elenco fisso che può non corrispondere al piano dell'utente. Se il
    fornitore non espone l'elenco, si ripiega sui modelli suggeriti.
    """
    provider = creds.provider
    if provider.dialect == "anthropic":
        # Anthropic non espone un elenco pubblico consultabile con la chiave.
        return provider.suggested_models

    url = (
        f"{creds.base_url}/models"
        if provider.dialect == "openai"
        else f"{creds.base_url}/models"
    )

    try:
        async with httpx.AsyncClient(timeout=TIMEOUT) as http:
            response = await http.get(url, headers=_headers(creds))
        if response.status_code >= 400:
            return provider.suggested_models
        data = response.json()
    except (httpx.HTTPError, ValueError):
        return provider.suggested_models

    if provider.dialect == "gemini":
        names = [
            m.get("name", "").removeprefix("models/")
            for m in data.get("models", [])
            if "generateContent" in m.get("supportedGenerationMethods", [])
        ]
    else:
        names = [m.get("id", "") for m in data.get("data", [])]

    names = sorted({n for n in names if n})
    return names or provider.suggested_models


async def verify(creds: AiCredentials) -> None:
    """
    Verifica che la chiave funzioni davvero, con una chiamata minima.

    Elencare i modelli non basta come prova: alcune chiavi leggono l'elenco
    ma non hanno credito per generare. Qui si chiede una risposta vera, la
    più corta possibile.
    """
    await chat(
        creds,
        system="Rispondi con la sola parola: ok",
        user="Test di connessione.",
        max_tokens=16,
        temperature=0.0,
    )
