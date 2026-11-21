# Python AI service — OWNER M1; NLP integration OWNER M2

## Contracts
See `contracts/openapi.yaml`. Validate Firebase ID token via Admin SDK and enforce role/confirmation before writing `source=assistant`/`source=face` device commands. Return a `command_id` and `pending` when accepted: that's **not a hardware success**; app waits for ACK in RTDB.

Face enrollment: admin-managed via Flutter → HTTPS FastAPI, consented face photo, generate and protect template, delete source image according to retention policy; never expose templates to Flutter. Verification: laptop webcam in controlled demo; unknown/revoked/uncertain face cannot dispatch unlock. Do not log raw frames.

NLP: text and STT both submit normalized `text` to the exact same `/assistant/interpret` route; ambiguous intents become `clarify`, not an action. Use allowlisted device/action pairs and confirm sensitive commands. Laptop API address on phone must be verified (phone `localhost` != laptop) before implementing screens.

No model code or credentials in this starter. APIs are draft until approved and implemented.

## AI runtime — local Hugging Face weights only (v0.3 clarification)
- **No hosted model APIs** (OpenAI API, Gemini API, Hugging Face Inference API, third-party transcription) for inference. The HTTP paths in `openapi.yaml` are endpoints **we build** in FastAPI on the laptop.
- `nlp/`: local intent/entity model and post-processing with deterministic action validation.
- `stt/`: local speech recognition model (not cloud speech-to-text). Flutter sends audio with consent to `POST /assistant/transcribe`; returns transcription; Flutter can then submit transcript to `/assistant/interpret`.
- `vision/`: local face detection, local embeddings and liveness/anti-spoof logic; don't treat matching alone as sufficient for secure access.
- `models/`: local files ignored by git. `model-registry.example.yaml` is the versioned manifest *template*, not actual weights or a model choice.
- Runtime uses explicit local model paths and offline/local loading flags; tests must confirm no unintended download or external inference call during a demo.
- See `docs/12-local-ai-models.md` before selecting any model.
