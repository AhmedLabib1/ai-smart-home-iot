"""Separate cloud-hostable, AUTHENTICATED Atrium intent API (NO device dispatch).

Vercel FastAPI entrypoint. Requires FIREBASE_SERVICE_ACCOUNT_JSON and GROQ_API_KEY.
For local tests: uvicorn app:app --host 127.0.0.1 --port 8080

This is *not* services/ai/api.py, which loads local computer vision modules.
"""
from __future__ import annotations

from collections import deque
from functools import lru_cache
import json
import os
import re
from threading import Lock
from time import monotonic

from fastapi import Depends, FastAPI, Header, HTTPException
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict, Field

from gemini_nlp.groq_client import GroqNLPError, interpret

app = FastAPI(title="Atrium Cloud NLP (intent only)", version="0.1.0")
_UID = re.compile(r"[A-Za-z0-9_-]{1,128}\Z")


class InterpretBody(BaseModel):
    model_config = ConfigDict(extra="forbid")
    text: str = Field(min_length=1, max_length=250)


@app.exception_handler(RequestValidationError)
async def invalid_request(_request, _exc):
    # Do not echo prompts or authorization headers in validation errors.
    return JSONResponse(status_code=422, content={"detail": "Invalid command input."})


@lru_cache(maxsize=1)
def _firebase_app():
    """Load a dedicated read-only service account from a server-side secret."""
    import firebase_admin

    project = os.environ.get("FIREBASE_PROJECT_ID", "").strip()
    database = os.environ.get("FIREBASE_DATABASE_URL", "").strip()
    if not project or not database.startswith("https://"):
        raise RuntimeError("FIREBASE_PROJECT_ID and HTTPS FIREBASE_DATABASE_URL are required")
    if os.environ.get("FIREBASE_AUTH_EMULATOR_HOST") or os.environ.get("FIREBASE_DATABASE_EMULATOR_HOST"):
        raise RuntimeError("This hosted service must not use Firebase emulators")
    raw = os.environ.get("FIREBASE_SERVICE_ACCOUNT_JSON", "").strip()
    if not raw:
        raise RuntimeError("FIREBASE_SERVICE_ACCOUNT_JSON is required")
    info = json.loads(raw)
    if not isinstance(info, dict) or info.get("type") != "service_account" or info.get("project_id") != project:
        raise RuntimeError("Firebase service account does not match configured project")
    from firebase_admin import credentials
    return firebase_admin.initialize_app(
        credentials.Certificate(info),
        options={"projectId": project, "databaseURL": database}, name="atrium-cloud-intent"
    )


def _require_approved_claims(claims: object) -> str:
    """The current project uses home_access/UID=true, NOT human role claims."""
    if not isinstance(claims, dict):
        raise HTTPException(status_code=401, detail="Invalid Firebase ID token.")
    uid = claims.get("uid")
    if not isinstance(uid, str) or not _UID.fullmatch(uid):
        raise HTTPException(status_code=401, detail="Invalid Firebase ID token.")
    if claims.get("device_id") is not None:
        raise HTTPException(status_code=403, detail="Device accounts cannot use the assistant.")
    return uid


def _verified_member(token: str) -> str:
    try:
        from firebase_admin import auth
        fb = _firebase_app()
        claims = auth.verify_id_token(token, app=fb, check_revoked=True)
    except Exception as exc:
        # Distinguish invalid/revoked tokens from Firebase service failures.
        from firebase_admin import auth
        if isinstance(exc, (ValueError, auth.InvalidIdTokenError, auth.ExpiredIdTokenError,
                            auth.RevokedIdTokenError, auth.UserDisabledError)):
            raise HTTPException(status_code=401, detail="Invalid or expired Firebase ID token.") from None
        raise HTTPException(status_code=503, detail="Firebase authentication unavailable.") from None
    uid = _require_approved_claims(claims)
    try:
        from firebase_admin import db
        if db.reference(f"/home_access/{uid}", app=fb).get() is not True:
            raise HTTPException(status_code=403, detail="Home access is not approved.")
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(status_code=503, detail="Home access lookup unavailable.") from None
    return uid


def require_approved_user(authorization: str | None = Header(default=None)) -> str:
    if not authorization or not authorization.startswith("Bearer "):
        raise HTTPException(status_code=401, detail="Firebase bearer ID token required.")
    token = authorization[7:]
    if not token or len(token) > 8192 or " " in token:
        raise HTTPException(status_code=401, detail="Invalid Firebase ID token.")
    return _verified_member(token)


class _LocalLimiter:
    """Small per-instance abuse guard; NOT a distributed production rate limiter."""

    def __init__(self, limit: int = 6, window: float = 60.0):
        self.limit, self.window = limit, window
        self.events: dict[str, deque[float]] = {}
        self.lock = Lock()

    def allow(self, uid: str) -> bool:
        now = monotonic()
        with self.lock:
            times = self.events.setdefault(uid, deque())
            while times and now - times[0] >= self.window:
                times.popleft()
            if len(times) >= self.limit:
                return False
            times.append(now)
            return True


limiter = _LocalLimiter()


@app.get("/healthz")
def healthz():
    return {"status": "ok", "mode": "intent_only"}


@app.post("/v1/assistant/interpret")
def interpret_command(body: InterpretBody, uid: str = Depends(require_approved_user)):
    # Do not dispatch, import Firebase command writers or accept a confirmed flag.
    if not body.text.strip():
        raise HTTPException(status_code=422, detail="Enter a command.")
    if not limiter.allow(uid):
        raise HTTPException(status_code=429, detail="Assistant requests temporarily limited.")
    key = os.environ.get("GROQ_API_KEY", "").strip()
    if not key:
        raise HTTPException(status_code=503, detail="Assistant is not configured.")
    try:
        return interpret(body.text, key, timeout=8)
    except GroqNLPError as exc:
        # Neither API key nor raw third-party HTTP error bodies are returned.
        status = 429 if exc.category == "rate_limit" else 503
        raise HTTPException(status_code=status,
                            detail="Assistant temporarily unavailable. No command was executed.") from None
