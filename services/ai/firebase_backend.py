"""Firebase identity, validated device actions and atomic command publication."""

from dataclasses import dataclass
import hashlib
import json
import os
import time
from urllib.parse import urlsplit
from uuid import uuid4

import firebase_admin
from firebase_admin import auth, db

ACTIONS = {
    "door": {"lock", "unlock"},
    "garage": {"turn_on", "turn_off"},
    "lighting": {"turn_on", "turn_off"},
    "climate": {"turn_on", "turn_off"},
    "security": {"arm", "disarm", "silence_alarm"},
}
SENSITIVE = {"unlock", "disarm"}


class ApiError(Exception):
    def __init__(self, status, code, message):
        super().__init__(message)
        self.status, self.code = status, code


@dataclass(frozen=True)
class Actor:
    uid: str
    role: str


def connect():
    project = os.environ.get("FIREBASE_PROJECT_ID") or "demo-smart-home"
    database = os.environ.get("FIREBASE_DATABASE_URL") or f"https://{project}-default-rtdb.firebaseio.com"
    if project.startswith("demo-"):
        for variable, port in [("FIREBASE_AUTH_EMULATOR_HOST", 9099),
                               ("FIREBASE_DATABASE_EMULATOR_HOST", 9000)]:
            host = os.environ.setdefault(variable, f"127.0.0.1:{port}")
            if urlsplit("//" + host).hostname not in {"127.0.0.1", "localhost", "::1"}:
                raise RuntimeError("Demo emulators must run on this laptop.")
    elif any(os.environ.get(v) for v in ("FIREBASE_AUTH_EMULATOR_HOST", "FIREBASE_DATABASE_EMULATOR_HOST")):
        raise RuntimeError("A live Firebase project requires live Auth and RTDB together.")
    if not database.startswith("https://"):
        raise RuntimeError("Use the Firebase HTTPS database URL.")
    return firebase_admin.initialize_app(options={
        "projectId": project, "databaseURL": database, "httpTimeout": 6,
    }, name="m1-" + uuid4().hex)


def authenticate(app, token):
    try:
        claims = auth.verify_id_token(token, app=app, check_revoked=True)
        account = auth.get_user(claims["uid"], app=app)
    except (ValueError, auth.InvalidIdTokenError, auth.UserDisabledError, auth.UserNotFoundError):
        raise ApiError(401, "UNAUTHENTICATED", "Sign in again.") from None
    live = account.custom_claims or {}
    role = claims.get("role")
    if account.disabled or role not in ("user", "admin") or live.get("role") != role or (
        "device_id" in claims or "device_id" in live
    ):
        raise ApiError(403, "FORBIDDEN", "A current human role is required.")
    return Actor(account.uid, role)


def now_ms():
    return time.time_ns() // 1_000_000


def command(command_id, actor, source, device, action):
    now = now_ms()
    return {"version": "1.0", "command_id": command_id, "device_id": device,
            "action": action, "source": source, "requested_by": actor.uid,
            "created_at_ms": now, "expires_at_ms": now + 10_000, "status": "pending"}


class Operation:
    """One writer per user/request, even if two server processes race."""

    def __init__(self, app, uid, request_id, signature):
        digest = hashlib.sha256(json.dumps([uid, request_id]).encode()).hexdigest()
        self.root = db.reference("/", app=app)
        self.path = "backend_requests/" + digest
        self.signature = signature

    def reserve(self):
        ref = self.root.child(self.path)
        previous, etag = ref.get(etag=True)
        if previous is None:
            won, previous, _ = ref.set_if_unchanged(etag, {"signature": self.signature})
            if won:
                return None
        if previous and previous.get("signature") == self.signature:
            if "result" in previous:
                return previous["result"]
            if "failure" in previous:
                raise ApiError(*previous["failure"])
        raise ApiError(409, "CONFLICT", "Request is in progress, interrupted, or has different input.")

    def finish(self, result, updates):
        # The durable receipt and its effects become visible together.
        self.root.update({**updates, self.path + "/result": result})
        return result

    def fail(self, error):
        self.root.child(self.path + "/failure").set([error.status, error.code, str(error)])
