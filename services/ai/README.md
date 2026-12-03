# Python AI service — OWNER M1; NLP integration OWNER M2

## Contracts
See `contracts/openapi.yaml`. Validate Firebase ID token via Admin SDK and enforce role/confirmation before writing `source=assistant`/`source=face` device commands. Return a `command_id` and `pending` when accepted: that's **not a hardware success**; app waits for ACK in RTDB.

Face enrollment: admin-managed via Flutter → HTTPS FastAPI, consented face photo, generate and protect template, delete source image according to retention policy; never expose templates to Flutter. Verification: laptop webcam in controlled demo; unknown/revoked/uncertain face cannot dispatch unlock. Do not log raw frames.

NLP: text and STT both submit normalized `text` to the exact same `/assistant/interpret` route; ambiguous intents become `clarify`, not an action. Use allowlisted device/action pairs and confirm sensitive commands. Laptop API address on phone must be verified (phone `localhost` != laptop) before implementing screens.

The M1 FastAPI service implements assistant dispatch, face enrollment, metadata listing, revocation and interactive demo verification. M2 owns the local interpretation and transcription models and their routes. The [vision CLI](vision/README.md) has a separate practice database.

## Run on the Windows laptop

From the repository root in PowerShell, start the local Auth and RTDB emulators.

```powershell
firebase.cmd emulators:start --only "auth,database" --project demo-smart-home
```

In a second terminal in the same directory, run the following commands. The camera preview requires an interactive Windows desktop. Run one server worker for the laptop camera.

```powershell
.\.venv\Scripts\python.exe -m pip install -r services/ai/requirements.txt
.\.venv\Scripts\python.exe -m services.ai.vision.cli download-models
.\.venv\Scripts\python.exe -m uvicorn services.ai.api:app --host 127.0.0.1 --port 8000
```

Open http://127.0.0.1:8000/docs. Use **Authorize** with the signed-in human's Firebase ID token. Flutter sends `Authorization: Bearer <ID token>`. Defaults target `demo-smart-home`, Auth port 9099 and RTDB port 9000. A deployed Firebase project requires its project ID, HTTPS database URL and Application Default Credentials on the backend only. Terminate TLS before accepting enrollment images or tokens from a phone. Use the Python package versions in `requirements.txt` and the current Windows user's DPAPI profile.

| Operation under `/v1` | Input and result |
| --- | --- |
| POST `/assistant/dispatch` | JSON fields `request_id`, `device_id`, `intent`, `confirmed`. Human roles can send allowed actions. Unlock and disarm require an admin token and explicit confirmation. A 202 response supplies the pending command ID. |
| POST `/faces/enrollments` | Admin multipart form with `display_name`, `consent_confirmed=true` and a single JPEG or PNG in `photo` (5 MiB, 8 megapixels maximum). Response contains the new person's metadata. |
| GET or DELETE enrollments | Admin GET `/faces/enrollments` lists metadata. DELETE `/faces/enrollments/{person_id}` removes the person and their encrypted template. |
| POST `/faces/verify-demo` | Admin JSON with a fresh `request_id` and `consent_confirmed=true`. At the laptop, follow the mirrored on-screen head-turn prompt and press Enter to authorize a demo unlock. Q cancels. The check requires one consistent registered identity, passive checks throughout, a randomized movement and local confirmation. |

Use an 8–64 character request ID containing letters, digits, underscores or hyphens. Preserve it on transport retries. The server reserves it per Firebase UID and commits the result and command in one RTDB update. A completed retry returns the original result and expiry. HTTP 409 means another attempt is in progress, the ID was used with different input, or a server stopped before committing. Check the same ID again before asking the operator to initiate a fresh action. Commands expire ten seconds after creation. For an accepted face decision, `event_id` is also the command ID. Observe `devices/door/acks/{event_id}` for the device result. Denials publish a sanitized alert at `events/{event_id}`.

Enrollment through the API uses `%LOCALAPPDATA%\SmartHomeFaceVision\backend\<project>\face_vision.sqlite3`. It is separate from CLI practice enrollments. Only register participants with their consent. Photos are decoded in memory. The database stores display metadata and a DPAPI-encrypted embedding. Revocation deletes the row with SQLite secure deletion and is checked again at command publication. Backup copies have their own retention lifecycle.

## Verification

Start the isolated emulators using `firebase.cmd emulators:start --config firebase/emulator-tests.json --only "auth,database" --project demo-smart-home-qa`. In another terminal run:

```powershell
.\.venv\Scripts\python.exe -m unittest discover -s tests/backend -p acceptance.py -v
.\.venv\Scripts\python.exe -m services.ai.vision.benchmark
```

The acceptance suite uses emulator sign-ins and the real database. Synthetic embeddings and controlled camera decisions test authorization flows without retaining personal data. The benchmark measures CPU model-stage latency on synthetic frames.

## AI runtime — local Hugging Face weights only (v0.3 clarification)
- **No hosted model APIs** (OpenAI API, Gemini API, Hugging Face Inference API, third-party transcription) for inference. The HTTP paths in `openapi.yaml` are endpoints **we build** in FastAPI on the laptop.
- `nlp/`: local intent/entity model and post-processing with deterministic action validation.
- `stt/`: local speech recognition model (not cloud speech-to-text). Flutter sends audio with consent to `POST /assistant/transcribe`; returns transcription; Flutter can then submit transcript to `/assistant/interpret`.
- `vision/`: local detection, embeddings, motion challenge and passive RGB checks for the model door. Treat the RGB result as a demo signal and retain the local confirmation step.
- `models/`: local files ignored by git. `model-registry.example.yaml` is the versioned manifest *template*, not actual weights or a model choice.
- Runtime uses explicit local model paths and offline/local loading flags; tests must confirm no unintended download or external inference call during a demo.
- See `docs/12-local-ai-models.md` before selecting any model.
