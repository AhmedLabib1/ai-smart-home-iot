"""Groq/Qwen command classification for Atrium. NEVER dispatches device commands.

Only transient transport/provider failures are retried. Every model output is
validated independently of the provider, and failures fail closed.
"""
from __future__ import annotations

import json
import time
from urllib import error, request

if __package__:
    from .client import INSTRUCTION, JSON_SCHEMA, GeminiNLPError, precheck, validate_model_output
else:
    from client import INSTRUCTION, JSON_SCHEMA, GeminiNLPError, precheck, validate_model_output

MODEL = "qwen/qwen3.8-27b"
URL = "https://api.groq.com/openai/v1/chat/completions"
USER_AGENT = "AtriumSmartHome/1.0"
MAX_ATTEMPTS = 2
MAX_RETRY_AFTER = 2.0  # Never block a smart-home UI for a long quota-reset wait.
_TRANSIENT_HTTP = frozenset({408, 429, 500, 502, 503, 504})


class GroqNLPError(RuntimeError):
    """Safe, sanitized API or validation error. No tokens or user input."""

    def __init__(self, message: str, *, category: str = "provider_error"):
        super().__init__(message)
        self.category = category


def make_payload(text: str) -> dict:
    """Use the same instruction/schema as Gemini, with local validation."""
    return {
        "model": MODEL,
        "messages": [
            {"role": "system", "content": INSTRUCTION},
            {"role": "user", "content": text},
        ],
        "temperature": 0,
        "max_completion_tokens": 300,
        "response_format": {
            "type": "json_schema",
            "json_schema": {
                "name": "atrium_intent",
                "strict": True,
                "schema": JSON_SCHEMA,
            },
        },
    }


def parse_response(text: str, data: object) -> dict:
    try:
        choice = data["choices"][0]
        if choice.get("finish_reason") != "stop":
            raise GroqNLPError("Groq response was incomplete or blocked.", category="bad_response")
        content = choice["message"]["content"]
        if not isinstance(content, str):
            raise GroqNLPError("Groq returned no text content.", category="bad_response")
        decoded = json.loads(content)
    except (TypeError, ValueError, KeyError, IndexError, AttributeError) as exc:
        raise GroqNLPError("Groq returned a response that cannot be safely parsed.",
                           category="bad_response") from exc
    try:
        return validate_model_output(text, decoded)
    except GeminiNLPError as exc:
        # Never pass untrusted model content to a device; no retry of invalid output.
        raise GroqNLPError(f"Untrusted Groq output: {exc}", category="unsafe_output") from exc


def _retry_delay(status: int, headers: object, attempt: int) -> float | None:
    """None means don't retry (notably long/missing Retry-After on HTTP 429)."""
    if status == 429:
        value = headers.get("Retry-After") if headers is not None else None
        if value is None:
            return None
        try:
            seconds = float(value)
        except (TypeError, ValueError):
            return None
        if not 0 <= seconds <= MAX_RETRY_AFTER:
            return None
        return seconds
    return min(0.5 * (attempt + 1), MAX_RETRY_AFTER)


def _http_error(exc: error.HTTPError) -> GroqNLPError:
    if exc.code == 429:
        return GroqNLPError("Groq rate limit hit (HTTP 429). Try later.", category="rate_limit")
    if exc.code in (401, 403):
        return GroqNLPError(f"Groq authentication/access failed (HTTP {exc.code}).",
                            category="authentication")
    if exc.code == 404:
        return GroqNLPError("Groq model not available for this API key (HTTP 404).",
                            category="model_unavailable")
    if exc.code in _TRANSIENT_HTTP:
        return GroqNLPError(f"Groq temporarily unavailable (HTTP {exc.code}).",
                            category="temporary_failure")
    return GroqNLPError(f"Groq request failed (HTTP {exc.code}).", category="provider_error")


def interpret(text: str, api_key: str, *, timeout: float = 25, max_attempts: int = MAX_ATTEMPTS) -> dict:
    """Classify exactly one command; never executes. Retry <=2 times by default.

    401/403/404/4xx, invalid JSON, and unsafe model output are not retried.
    Short 429 Retry-After, temporary 5xx, and transport failures may retry once.
    """
    rejected = precheck(text)
    if rejected is not None:
        return rejected
    if not api_key or not api_key.strip():
        raise GroqNLPError("GROQ_API_KEY is missing.", category="configuration")
    if not isinstance(max_attempts, int) or not 1 <= max_attempts <= 3:
        raise ValueError("max_attempts must be 1, 2 or 3")
    if timeout <= 0:
        raise ValueError("timeout must be positive")

    body = json.dumps(make_payload(text), ensure_ascii=False).encode("utf-8")
    req = request.Request(
        URL,
        method="POST",
        data=body,
        headers={"Content-Type": "application/json",
                 "Authorization": f"Bearer {api_key.strip()}",
                 "User-Agent": USER_AGENT},
    )
    for attempt in range(max_attempts):
        try:
            with request.urlopen(req, timeout=timeout) as resp:
                if resp.status != 200:
                    raise GroqNLPError(f"Groq returned HTTP {resp.status}.", category="provider_error")
                raw = resp.read(128_001)
                if len(raw) > 128_000:
                    raise GroqNLPError("Groq response exceeds safety limit.", category="bad_response")
                data = json.loads(raw)
            return parse_response(text, data)
        except error.HTTPError as exc:
            if attempt + 1 < max_attempts and exc.code in _TRANSIENT_HTTP:
                delay = _retry_delay(exc.code, exc.headers, attempt)
                if delay is not None:
                    time.sleep(delay)
                    continue
            raise _http_error(exc) from None
        except (error.URLError, TimeoutError) as exc:
            if attempt + 1 < max_attempts:
                time.sleep(min(0.5 * (attempt + 1), MAX_RETRY_AFTER))
                continue
            raise GroqNLPError("Unable to reach Groq. Check internet and try again.",
                               category="network") from None
        except (TypeError, ValueError) as exc:
            raise GroqNLPError("Groq returned malformed JSON.", category="bad_response") from None
    raise AssertionError("Unreachable: bounded retry loop must either return or raise")
