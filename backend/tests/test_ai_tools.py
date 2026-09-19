"""
Conversazioni con strumenti nei tre dialetti.

Una stessa conversazione (domanda, chiamata a uno strumento, risultato) deve
diventare la richiesta che ciascun fornitore si aspetta, e le loro risposte
devono tornare nella stessa forma.
"""
import json

from services.ai.client import (
    ToolCall,
    _COSTRUTTORI,
    _parse_tools_response,
)
from services.ai.credentials import build_credentials

STRUMENTI = [
    {
        "name": "cerca_movimenti",
        "description": "Cerca movimenti.",
        "parameters": {
            "type": "object",
            "properties": {"testo": {"type": "string"}},
            "additionalProperties": False,
        },
    }
]


def _conversazione(raw=None):
    return [
        {"role": "user", "content": "Quanto spendo da Elite?"},
        {
            "role": "assistant",
            "content": "",
            "tool_calls": [ToolCall("c1", "cerca_movimenti", {"testo": "elite"})],
            "raw": raw,
        },
        {"role": "tool", "tool_call_id": "c1", "name": "cerca_movimenti", "content": '{"trovati": 2}'},
    ]


def _richiesta(provider, chiave, raw=None):
    creds = build_credentials(provider, chiave, None)
    costruttore = _COSTRUTTORI[creds.provider.dialect]
    return creds, costruttore(creds, "Istruzioni", _conversazione(raw), STRUMENTI, 500, 0.2)


def test_openai():
    creds, (url, payload) = _richiesta("openai", "sk-prova")
    assert url.endswith("/chat/completions")
    assert payload["tools"][0]["function"]["name"] == "cerca_movimenti"
    ruoli = [m["role"] for m in payload["messages"]]
    assert ruoli == ["system", "user", "assistant", "tool"]
    chiamata = payload["messages"][2]["tool_calls"][0]
    assert json.loads(chiamata["function"]["arguments"]) == {"testo": "elite"}
    assert payload["messages"][3]["tool_call_id"] == "c1"

    turno = _parse_tools_response(creds, {"choices": [{"message": {
        "content": None,
        "tool_calls": [{"id": "z", "type": "function", "function": {
            "name": "cerca_movimenti", "arguments": '{"testo": "coop"}'}}],
    }}]})
    assert turno.tool_calls == [ToolCall("z", "cerca_movimenti", {"testo": "coop"})]
    assert turno.text == ""


def test_anthropic():
    blocchi = [{"type": "tool_use", "id": "c1", "name": "cerca_movimenti", "input": {"testo": "elite"}}]
    creds, (url, payload) = _richiesta("anthropic", "sk-ant-prova", raw=blocchi)
    assert url.endswith("/messages")
    assert payload["system"] == "Istruzioni"
    assert payload["tools"][0]["input_schema"]["properties"] == {"testo": {"type": "string"}}
    assert [m["role"] for m in payload["messages"]] == ["user", "assistant", "user"]
    # La risposta del modello torna com'era, il risultato come tool_result.
    assert payload["messages"][1]["content"] == blocchi
    assert payload["messages"][2]["content"][0] == {
        "type": "tool_result", "tool_use_id": "c1", "content": '{"trovati": 2}'
    }

    turno = _parse_tools_response(creds, {"content": [
        {"type": "text", "text": "Controllo."},
        {"type": "tool_use", "id": "t9", "name": "cerca_movimenti", "input": {}},
    ]})
    assert turno.text == "Controllo."
    assert turno.tool_calls[0].id == "t9"


def test_gemini():
    parti = [{"functionCall": {"name": "cerca_movimenti", "args": {"testo": "elite"}},
              "thoughtSignature": "firma"}]
    creds, (url, payload) = _richiesta("gemini", "AIza-prova", raw=parti)
    assert url.endswith(":generateContent")
    dichiarazione = payload["tools"][0]["functionDeclarations"][0]
    # Gemini rifiuta le chiavi di JSON Schema che non conosce.
    assert "additionalProperties" not in dichiarazione["parameters"]
    assert "responseMimeType" not in payload["generationConfig"]
    assert [c["role"] for c in payload["contents"]] == ["user", "model", "user"]
    # La firma del ragionamento torna indietro: senza, Gemini rifiuta il passo.
    assert payload["contents"][1]["parts"] == parti
    risposta = payload["contents"][2]["parts"][0]["functionResponse"]
    assert risposta["name"] == "cerca_movimenti"

    turno = _parse_tools_response(creds, {"candidates": [{"content": {"parts": [
        {"text": "pensiero", "thought": True},
        {"functionCall": {"name": "cerca_movimenti", "args": {"testo": "coop"}}},
    ]}}]})
    assert turno.text == ""
    assert turno.tool_calls[0].arguments == {"testo": "coop"}


def test_gemini_piu_risultati_in_un_turno():
    creds = build_credentials("gemini", "AIza-prova", None)
    messaggi = _conversazione() + [
        {"role": "tool", "tool_call_id": "c2", "name": "andamento_mensile", "content": "{}"}
    ]
    _, payload = _COSTRUTTORI["gemini"](creds, "S", messaggi, STRUMENTI, 100, 0)
    assert len(payload["contents"]) == 3
    assert len(payload["contents"][2]["parts"]) == 2
