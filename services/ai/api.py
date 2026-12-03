"""M1 FastAPI application for trusted dispatch and local face administration."""

from contextlib import asynccontextmanager
from datetime import datetime
from io import BytesIO
import os
from pathlib import Path
from threading import Lock
from uuid import uuid4

import cv2
import firebase_admin
import numpy as np
from fastapi import Depends, FastAPI, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from firebase_admin.exceptions import FirebaseError
from PIL import Image, UnidentifiedImageError
from pydantic import BaseModel, ConfigDict, Field, StrictBool
from starlette.concurrency import run_in_threadpool
from starlette.exceptions import HTTPException
from starlette.formparsers import MultiPartException, MultiPartParser
from starlette.datastructures import UploadFile

from .firebase_backend import ACTIONS, SENSITIVE, Actor, ApiError, Operation, authenticate, command, connect, now_ms
from .vision.config import DATA_DIRECTORY
from .vision.face_engine import FaceEngine
from .vision.liveness import Decision, PassiveCheck, verify_camera
from .vision.storage import FaceStore


@asynccontextmanager
async def lifespan(app):
    fb = connect()
    try:
        app.state.firebase = fb
        directory = Path(os.environ.get("M1_FACE_STORE", DATA_DIRECTORY / "backend" / fb.project_id))
        app.state.store = FaceStore(directory)
        app.state.camera = Lock()
        yield
    finally:
        firebase_admin.delete_app(fb)


app = FastAPI(title="Smart Home M1", lifespan=lifespan)
bearer = HTTPBearer(auto_error=False)


def current_actor(req: Request, credentials: HTTPAuthorizationCredentials = Depends(bearer)):
    if credentials is None:
        raise ApiError(401, "UNAUTHENTICATED", "Firebase bearer ID token required.")
    return authenticate(req.app.state.firebase, credentials.credentials)


def administrator(actor: Actor = Depends(current_actor)):
    if actor.role != "admin":
        raise ApiError(403, "FORBIDDEN", "Admin role required.")
    return actor


def error_response(req, status, code, message):
    return JSONResponse({"version": "1.0", "request_id": getattr(req.state, "request_id", uuid4().hex),
                         "error_code": code, "message": message}, status_code=status,
                        headers={"WWW-Authenticate": "Bearer"} if status == 401 else {})


@app.exception_handler(ApiError)
async def api_error(req, exc):
    return error_response(req, exc.status, exc.code, str(exc))


@app.exception_handler(RequestValidationError)
async def invalid(req, exc):
    return error_response(req, 422, "INVALID_INPUT", "Invalid request fields.")


@app.exception_handler(FirebaseError)
async def unavailable(req, exc):
    return error_response(req, 503, "INTERNAL_ERROR", "Firebase is unavailable. Retry with the same request ID.")


@app.exception_handler(HTTPException)
async def http_error(req, exc):
    return error_response(req, exc.status_code, "INVALID_INPUT", str(exc.detail))


class Body(BaseModel):
    model_config = ConfigDict(extra="forbid")
    request_id: str = Field(pattern=r"^[A-Za-z0-9_-]{8,64}$")


class Dispatch(Body):
    intent: str
    device_id: str
    confirmed: StrictBool


class Verify(Body):
    consent_confirmed: StrictBool


@app.post("/v1/assistant/dispatch", status_code=202)
def dispatch(body: Dispatch, req: Request, actor: Actor = Depends(current_actor)):
    req.state.request_id = body.request_id
    if body.intent not in ACTIONS.get(body.device_id, ()):
        raise ApiError(422, "INVALID_INPUT", "Unsupported device and action.")
    if body.intent in SENSITIVE and (actor.role != "admin" or not body.confirmed):
        raise ApiError(403, "FORBIDDEN", "Admin role and explicit confirmation required.")
    op = Operation(req.app.state.firebase, actor.uid, body.request_id,
                   ["assistant", body.device_id, body.intent, body.confirmed])
    previous = op.reserve()
    if previous is not None:
        return previous
    cid = uuid4().hex
    record = command(cid, actor, "assistant", body.device_id, body.intent)
    return op.finish({"command_id": cid, "status": "pending"},
                     {f"devices/{body.device_id}/commands/{cid}": record})


def metadata(person):
    return {"version": "1.0", "person_id": person.person_id, "display_name": person.name,
            "enabled": True, "created_at_ms": int(datetime.fromisoformat(person.enrolled_at).timestamp() * 1000),
            "face_template_version": "sface-2021dec"}


@app.get("/v1/faces/enrollments")
def list_people(req: Request, actor: Actor = Depends(administrator)):
    return [metadata(person) for person in req.app.state.store.list_people()]


PHOTO_LIMIT = 5 * 1024 * 1024


class PhotoParser(MultiPartParser):
    # The entire input is bounded before parsing. Keep this upload in memory.
    spool_max_size = PHOTO_LIMIT + 16384


async def limited_upload(req):
    total = 0
    async for chunk in req.stream():
        total += len(chunk)
        if total > PhotoParser.spool_max_size:
            raise ApiError(413, "INVALID_INPUT", "Photo exceeds the 5 MiB limit.")
        yield chunk


def enroll_photo(store, raw, name):
    try:
        with Image.open(BytesIO(raw)) as image:
            if image.format not in {"JPEG", "PNG"} or image.width * image.height > 8_000_000:
                raise ValueError("Use a JPEG or PNG up to 8 megapixels.")
            frame = cv2.cvtColor(np.asarray(image.convert("RGB")), cv2.COLOR_RGB2BGR)
    except (UnidentifiedImageError, OSError, Image.DecompressionBombError, ValueError) as exc:
        raise ApiError(422, "INVALID_INPUT", "Invalid image format or dimensions.") from exc
    try:
        engine = FaceEngine()
    except (ValueError, cv2.error, OSError) as exc:
        raise ApiError(503, "MODEL_UNAVAILABLE", "Face models unavailable.") from exc
    try:
        vector = engine.enrollment_embedding(frame)
        return metadata(store.enroll(name, vector, consent=True, require_primary=False))
    except ValueError as exc:
        raise ApiError(422, "INVALID_INPUT", str(exc)) from exc
    except cv2.error as exc:
        raise ApiError(422, "INVALID_INPUT", "Face processing failed for this photo.") from exc


enrollment_schema = {"type": "object", "required": ["display_name", "consent_confirmed", "photo"],
                     "properties": {"display_name": {"type": "string"}, "consent_confirmed": {"type": "boolean"},
                                    "photo": {"type": "string", "format": "binary"}}}


@app.post("/v1/faces/enrollments", status_code=201, openapi_extra={"requestBody": {"required": True,
          "content": {"multipart/form-data": {"schema": enrollment_schema}}}})
async def enroll(req: Request, actor: Actor = Depends(administrator)):
    if req.headers.get("content-type", "").split(";")[0].lower() != "multipart/form-data":
        raise ApiError(415, "INVALID_INPUT", "Multipart form required.")
    try:
        form = await PhotoParser(req.headers, limited_upload(req), max_files=1, max_fields=2,
                                 max_part_size=1024).parse()
    except MultiPartException as exc:
        raise ApiError(422, "INVALID_INPUT", "Invalid enrollment form.") from exc
    try:
        photo, name = form.get("photo"), form.get("display_name")
        if form.get("consent_confirmed") != "true" or not isinstance(name, str) or not isinstance(photo, UploadFile):
            raise ApiError(422, "INVALID_INPUT", "Name, photo and explicit consent are required.")
        if photo.content_type not in {"image/jpeg", "image/png"}:
            raise ApiError(415, "INVALID_INPUT", "Use a JPEG or PNG photo.")
        raw = await photo.read(PHOTO_LIMIT + 1)
        if len(raw) > PHOTO_LIMIT:
            raise ApiError(413, "INVALID_INPUT", "Photo exceeds the 5 MiB limit.")
        return await run_in_threadpool(enroll_photo, req.app.state.store, raw, name)
    finally:
        await form.close()


@app.delete("/v1/faces/enrollments/{person_id}", status_code=204)
def revoke(person_id: str, req: Request, actor: Actor = Depends(administrator)):
    if not req.app.state.store.revoke(person_id):
        raise ApiError(404, "INVALID_INPUT", "Person not found.")
    return Response(status_code=204)


@app.post("/v1/faces/verify-demo")
def verify(body: Verify, req: Request, actor: Actor = Depends(administrator),
           credentials: HTTPAuthorizationCredentials = Depends(bearer)):
    req.state.request_id = body.request_id
    if not body.consent_confirmed:
        raise ApiError(422, "INVALID_INPUT", "Explicit consent required.")
    state = req.app.state
    op = Operation(state.firebase, actor.uid, body.request_id, ["face", True])
    previous = op.reserve()
    if previous is not None:
        return previous
    if not state.camera.acquire(blocking=False):
        error = ApiError(409, "CONFLICT", "Camera in use. Start a new request when available.")
        op.fail(error)
        raise error
    try:
        try:
            engine, passive = FaceEngine(), PassiveCheck()
        except (ValueError, OSError, cv2.error) as exc:
            raise ApiError(503, "MODEL_UNAVAILABLE", "Offline models unavailable.") from exc
        try:
            decision = verify_camera(engine, passive, state.store.load_templates())
        except (RuntimeError, OSError, cv2.error) as exc:
            raise ApiError(503, "CAMERA_UNAVAILABLE", "Laptop camera or preview unavailable.") from exc
        if decision.decision == "allow_demo":
            # Recheck the token and active enrollment immediately before the trusted write.
            if authenticate(state.firebase, credentials.credentials).role != "admin":
                raise ApiError(403, "FORBIDDEN", "Admin role required.")
            with state.store.authorized_for_dispatch(decision.person_id) as active:
                if active:
                    return publish_decision(op, body.request_id, actor, decision)
            decision = Decision("deny", "not_authorized")
        return publish_decision(op, body.request_id, actor, decision)
    except ApiError as exc:
        op.fail(exc)
        raise
    finally:
        state.camera.release()


def publish_decision(op, request_id, actor, decision):
    eid = uuid4().hex
    result = {"version": "1.0", "event_id": eid, "request_id": request_id,
              "decision": decision.decision, "reason_code": decision.reason}
    if decision.decision == "allow_demo":
        # The verification event ID also identifies its pending door command and ACK.
        updates = {f"devices/door/commands/{eid}": command(eid, actor, "face", "door", "unlock"),
                   f"backend_face_events/{eid}": result}
    else:
        updates = {f"events/{eid}": {"version": "1.0", "event_id": eid, "device_id": "door",
                   "type": "face_denied", "severity": "warning", "created_at_ms": now_ms(),
                   "message_code": decision.reason}}
    return op.finish(result, updates)
