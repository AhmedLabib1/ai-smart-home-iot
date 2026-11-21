# Local Hugging Face model plan (AI policy v0.3)

Status: **LOCAL INFERENCE APPROVED IN PRINCIPLE BY USER; EXACT MODEL CHOICES PROPOSED/OPEN**. This documents a *self-hosted inference* project. FastAPI endpoints are the team's interface; they are **not** external AI model APIs.

## Three workloads

1. **NLP (M2):** text command -> intent + slots/entities -> deterministic command allowlist, role checks, clarification, optional confirmation -> Firebase command dispatch. Choose a suitable downloaded open-weight classifier/extractor, or lightweight embedding model + intent classifier; a large LLM is **not required**. Make Arabic/Egyptian dialect and English test sets.
2. **STT (M2):** microphone on Flutter -> audio capture with explicit consent -> POST `/assistant/transcribe` on laptop FastAPI -> locally loaded open-weight STT model -> text -> same `/assistant/interpret` path as typed input. Reject excessively long/unsupported audio; erase uploaded audio once processed (unless explicitly required/consented otherwise). No cloud STT.
3. **Face recognition (M1):** approved Flutter enrollment -> local image processing on laptop; face detect, quality checks, local embedding model -> protected template storage. Laptop webcam verifies live person with liveness checks; only allowed on a **demo model lock** after policy. Handle unknown/ambiguous/revoked as DENY. Models and training data require appropriate licenses and informed consent.

## Model selection gate — MUST complete before freezing names
For each workload, record in `services/ai/model-registry.yaml` (local; do not publish secrets):
- Hugging Face model repository ID, specific immutable git revision/commit hash, architecture, weight format/size, processor/tokenizer revision, license and any attribution or restrictions, model card link.
- Actual download directory and checksum/version record, runtime library + version, CPU/GPU requirements and benchmark machine.
- Input/output specifications, evaluation dataset consent and provenance, accuracy/error/false-positive/latency tests and fallback when unavailable.
- Distinguish free-to-download from open-weight vs open-source; **verify individual model licenses**, especially for facial recognition. Don't assume all HF models permit commercial use or redistribution.

## Reproducible setup
- Development may access the internet to install packages and download weights once.
- Use a setup script with pinned model revisions and cryptographic hashes where possible; keep an optional private model cache outside git.
- Application startup must use **local files**; don't silently query/download weights during demo.
- Never commit raw frames, audio, face photos, biometric embeddings, access tokens, Firebase Admin service-account keys, or large weights.
- Do not claim models will run on a laptop until benchmarked on its actual available RAM/VRAM/CPU/GPU.

## Operational safety
- The Flutter/AI internal API must be authenticated. Protect the laptop endpoint on the LAN; do not expose it publicly without appropriate TLS/auth design.
- For demo door only: face-matching result is NOT a sufficient sole proof of identity; add anti-spoofing and a fallback authorization factor or manual admin confirmation.
- The actual door's physical OPEN/CLOSED state remains separate from servo requested lock angle.
- RTDB and user auth still require an online Firebase connection. Model inference itself can be performed without internet once the models are cached.

## Owners and freeze status
- M1: local face model, local model loader, private face-template store, backend auth.
- M2: local STT model, local NLP model, transcribe/interpret UX and latency integration.
- M6: laptop deployment checklist, mock/offline tests, reproducibility records.
- All owners approve the model IDs/revisions and workloads together after measured tests.
