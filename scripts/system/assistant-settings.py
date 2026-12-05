#!/usr/bin/env python3
import json
import math
import os
import re
import sys
import tempfile
from pathlib import Path
from urllib.parse import urlsplit

AGENT = Path(os.environ.get("PI_CODING_AGENT_DIR") or Path.home() / ".pi/agent").expanduser()
MODELS = AGENT / "models.json"
SETTINGS = AGENT / "settings.json"
AUTH = AGENT / "auth.json"
LOCAL = Path(os.environ.get("XDG_CONFIG_HOME") or Path.home() / ".config") / "clavis/assistant.json"
PERMISSIONS = LOCAL.parent / "assistant-permissions"
PROTECTED_TOOLS = ("bash", "edit", "write")
APIS = {"openai-completions", "openai-responses", "anthropic-messages", "google-generative-ai"}
LEVELS = {"off", "minimal", "low", "medium", "high", "xhigh", "max"}
RATES = ("input", "output", "cacheRead", "cacheWrite")


def load(path):
    try:
        data = json.loads(path.read_text(encoding="utf-8-sig"))
    except FileNotFoundError:
        return {}
    if not isinstance(data, dict):
        raise ValueError("Expected a JSON object")
    return data


def save(path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    # Replace the target atomically and never widen credential file permissions.
    path = path.resolve()
    with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            json.dump(data, stream, ensure_ascii=False, indent=2, allow_nan=False)
            stream.write("\n")
            stream.flush()
            os.fsync(stream.fileno())
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def always_allowed_tools():
    return [tool for tool in PROTECTED_TOOLS if (PERMISSIONS / tool).is_file()]


def snapshot():
    providers = []
    auth = load(AUTH)
    for key, data in load(MODELS).get("providers", {}).items():
        models = []
        for model in data.get("models", []):
            cost = model.get("cost", {})
            models.append({
                "id": model["id"], "name": model.get("name", ""),
                "contextWindow": model.get("contextWindow", 128000), "maxTokens": model.get("maxTokens", 16384),
                "reasoning": bool(model.get("reasoning")), "image": "image" in model.get("input", []),
                "cost": {rate: cost.get(rate, 0) for rate in RATES},
            })
        endpoint = urlsplit(data.get("baseUrl", ""))
        # Credentials and potentially sensitive URL components stay out of the UI snapshot.
        base_url = data.get("baseUrl", "") if not (endpoint.username or endpoint.password or endpoint.query or endpoint.fragment) else ""
        providers.append({"id": key, "baseUrl": base_url, "api": data.get("api", ""), "storedAuth": key in auth, "models": models})
    prefs = load(SETTINGS)
    return {"providers": providers, "defaultProvider": prefs.get("defaultProvider", ""),
            "defaultModel": prefs.get("defaultModel", ""), "thinking": prefs.get("defaultThinkingLevel", ""),
            "idleSeconds": load(LOCAL).get("idleSeconds", 60), "alwaysAllowedTools": always_allowed_tools()}


def identifier(value, pattern):
    if not isinstance(value, str) or not re.fullmatch(pattern, value):
        raise ValueError("Invalid identifier")
    return value


def integer(value, minimum, maximum):
    if type(value) is not int or not minimum <= value <= maximum:
        raise ValueError("Invalid numeric range")
    return value


def update_general(request):
    prefs = load(SETTINGS)
    level = request["thinking"]
    seconds = integer(request["idleSeconds"], 0, 3600)
    if level and level not in LEVELS:
        raise ValueError("Invalid thinking level")
    provider, model = request["defaultProvider"].strip(), request["defaultModel"].strip()
    if bool(provider) != bool(model):
        raise ValueError("Both default model fields are required")
    if provider:
        identifier(provider, r"[A-Za-z0-9][A-Za-z0-9_.-]{0,99}")
        identifier(model, r"[^\s\x00-\x1f\x7f]{1,200}")
        prefs.update(defaultProvider=provider, defaultModel=model)
    else:
        prefs.pop("defaultProvider", None)
        prefs.pop("defaultModel", None)
    if level:
        prefs["defaultThinkingLevel"] = level
    else:
        prefs.pop("defaultThinkingLevel", None)
    if prefs != load(SETTINGS):
        save(SETTINGS, prefs)
    save(LOCAL, load(LOCAL) | {"idleSeconds": seconds})


def update_catalog(request):
    provider = identifier(request["provider"], r"[A-Za-z0-9][A-Za-z0-9_.-]{0,99}")
    data = load(MODELS)
    providers = data.setdefault("providers", {})
    if request["action"] == "provider":
        url = request["baseUrl"].strip()
        parts = urlsplit(url)
        local_http = parts.scheme == "http" and parts.hostname in {"localhost", "127.0.0.1", "::1"}
        if (parts.scheme != "https" and not local_http) or not parts.hostname or parts.username or parts.password or parts.query or parts.fragment or any(c.isspace() for c in url):
            raise ValueError("Use HTTPS or a loopback HTTP address")
        api = request["api"]
        if api not in APIS:
            raise ValueError("Unsupported API")
        entry = providers.setdefault(provider, {})
        entry.update(baseUrl=url.rstrip("/"), api=api)
        credential = request.get("credential", "").strip()
        if credential:
            if provider in load(AUTH):
                raise ValueError("Update stored credentials through Pi login")
            if request.get("environment"):
                entry["apiKey"] = "$" + identifier(credential, r"[A-Za-z_][A-Za-z0-9_]*")
            else:
                if any(ord(c) < 32 for c in credential) or len(credential) > 8192:
                    raise ValueError("Invalid credential")
                # Pi treats unescaped dollars as interpolation and a leading ! as a command.
                literal = credential.replace("$", "$$")
                entry["apiKey"] = "$" + literal if literal.startswith("!") else literal
    else:
        ident = identifier(request["id"].strip(), r"[^\s\x00-\x1f\x7f]{1,200}")
        entry = providers[provider]
        models = entry.setdefault("models", [])
        existing_id = request.get("existingId", "")
        index = next((i for i, model in enumerate(models) if model.get("id") == existing_id), None)
        if existing_id and index is None:
            raise ValueError("The model being edited no longer exists")
        if any(i != index and model.get("id") == ident for i, model in enumerate(models)):
            raise ValueError("This model ID already exists for the provider")
        original = models[index] if index is not None else {}
        updated = dict(original)
        context = integer(request["contextWindow"], 1, 100_000_000)
        maximum = integer(request["maxTokens"], 1, context)
        prices = request["cost"]
        for key in RATES:
            if type(prices[key]) not in (int, float) or not math.isfinite(prices[key]) or prices[key] < 0:
                raise ValueError("Invalid token price")
        updated.update(id=ident, name=request["name"].strip() or ident,
                       contextWindow=context, maxTokens=maximum, reasoning=bool(request["reasoning"]),
                       input=["text", "image"] if request["image"] else ["text"],
                       cost=original.get("cost", {}) | {key: prices[key] for key in RATES})
        if index is None:
            models.append(updated)
        else:
            models[index] = updated

        if existing_id and existing_id != ident:
            prefs = load(SETTINGS)
            if prefs.get("defaultProvider") == provider and prefs.get("defaultModel") == existing_id:
                prefs["defaultModel"] = ident
                save(MODELS, data)
                try:
                    save(SETTINGS, prefs)
                except (OSError, ValueError):
                    models[index] = original
                    save(MODELS, data)
                    raise
                return
    save(MODELS, data)


def main():
    os.umask(0o077)
    if sys.argv[1:] == ["--preferences"]:
        seconds = load(LOCAL).get("idleSeconds", 60)
        print(json.dumps({"idleSeconds": integer(seconds, 0, 3600),
                          "alwaysAllowedTools": always_allowed_tools()}))
        return
    request = json.loads(sys.stdin.readline(65536))
    action = request["action"]
    if action == "general":
        update_general(request)
    elif action == "revoke-permission":
        tool = request["tool"]
        if tool not in PROTECTED_TOOLS:
            raise ValueError("Unknown protected tool")
        (PERMISSIONS / tool).unlink(missing_ok=True)
        print(json.dumps({"alwaysAllowedTools": always_allowed_tools()}))
        return
    elif action in {"provider", "model"}:
        update_catalog(request)
    elif action != "read":
        raise ValueError("Unknown operation")
    print(json.dumps(snapshot(), ensure_ascii=False, allow_nan=False))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, AttributeError, OverflowError):
        raise SystemExit("Assistant settings operation failed") from None
