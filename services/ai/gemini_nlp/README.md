# Atrium Gemini NLP | Phase A — Intent-only evaluation

This is a **new, independent prototype**. It intentionally leaves the existing Flutter, Firebase rules, ESP32 firmware, FastAPI, face recognition, and local-model NLP files unchanged.

## Setup (Windows CMD)

1. Create a Gemini API key for the **Google AI Studio project with a Gemini 3.5 Flash-Lite Free Tier quota**: https://aistudio.google.com/api-keys
2. Keep the key private; **never paste it into ChatGPT, GitHub, Flutter, a screenshot, or a committed file**.
3. From the Git repository root, run:

   ```cmd
   py -3.11 -m unittest discover -s services\ai\gemini_nlp -p "test_*.py" -v
   py -3.11 services\ai\gemini_nlp\cli.py
   ```

4. At `Gemini API key (hidden; not saved):`, paste the key locally. It is not printed or written to disk. Type `exit` to quit.
5. Test one command at a time, for example:
   - `اطفي نور الصالة`
   - `Turn on outdoor light`
   - `شغل المروحة`
   - `Lock the front door`
   - `Disarm security` (should require confirmation)
   - `افتح باب الجراج` (unsupported: garage has indicator LED, not motorized door)
   - `شغل النور` (ambiguous: Living versus Outdoor)
   - `Do not unlock the door` (not executed)

The model may make classification mistakes. Collect a labeled English/Egyptian test set and measure correct actions, false actions, and ambiguity rejection before **any** connection to hardware. No device execution happens in this phase: every printed result contains `executed: false`.

## Design

- Model: `gemini-3.5-flash-lite` via REST `generateContent` using `responseJsonSchema` and local strict allowlist validation.
- Inputs: one plaintext command, <=250 characters. Only the command text goes to Gemini.
- API key: process memory only (or `GEMINI_API_KEY` environment variable if manually set); no `.env` file or secret checked into Git.
- Device ID / action pairs match Atrium commands: Lighting Living+Outdoor; Garage parking indicator; Climate fan; Door servo lock; Security.
- `unlock` and `disarm` always set `needs_confirmation=true`, regardless of model output.
- The model does **not** send any Firebase command; negative, conditional, scheduled, multi-action and unknown requests fail closed when detected. A backend must do its own full Firebase Auth checks, allowlist checks, confirmation and replay protection **again** before dispatch, followed by ACK monitoring.
- The quick pre-check is conservative, not comprehensive. It is **not** sufficient security validation for production.

## Notes on deployment

- Do NOT embed the Gemini key in a compiled Flutter APK or direct Flutter-to-Gemini calls; APK keys are extractable.
- Firebase Cloud Functions deployment requires Firebase Blaze (billing account) even though a small usage allowance may be free. **Do not switch billing plans without deciding this explicitly.** Another secure hosted backend is possible, subject to host requirements. Until selected, this CLI tests only the NLP model from the laptop.
- 401/403: wrong or restricted key/project. 404: model inaccessible in key's project. 429: rate limit. The CLI makes no automatic retries.
- On the Gemini Free Tier, user content can be used to improve models; only use synthetic example commands, not sensitive personal data.

References: https://ai.google.dev/api/generate-content , https://ai.google.dev/gemini-api/docs/structured-output , https://firebase.google.com/docs/projects/billing/firebase-pricing-plans

## Phase B — Groq Qwen vs Gemini comparison

This is still an **intent-only experiment**; no Firebase command, hardware actuation,
FastAPI deployment, or Flutter changes are included.

- **Gemini**: `gemini-3.5-flash-lite` (same Phase A API key).
- **Groq**: `qwen/qwen3.8-27b` via `https://api.groq.com/openai/v1/chat/completions`.
- Both use **the exact same `INSTRUCTION` and `JSON_SCHEMA`** in `client.py`.
  Strict Structured Outputs are enabled for the Groq model; both clients then apply
  the **same local `precheck` and `validate_model_output`** to reject unsupported
  devices, invalid JSON, ambiguous lighting and unsafe actions.
- The prompt now clarifies `open/close door` = demo servo `unlock/lock` and
  `garage light` = the **garage parking indicator LED, not a motorized garage door**.
  This wording change is applied to **both** Gemini and Groq, avoiding an unfair
  prompt advantage for one provider.

From Windows **CMD** at `ai-smart-home-iot` root:

```cmd
py -3.11 -m unittest discover -s services\ai\gemini_nlp -p "test_*.py" -v
py -3.11 services\ai\gemini_nlp\groq_cli.py
```

`groq_cli.py` prompts for the **Groq** API key (hidden; not persisted).
Try `افتح الباب`, `اطفي لمبة الجراج`, `متفتحش الباب`, `turn off the outdoor light`.
Every result has `executed: false`. Exit with `exit`.

### A/B evaluation of 50 synthetic English + Egyptian Arabic cases

Run a **small pilot** first:

```cmd
py -3.11 services\ai\gemini_nlp\compare.py --limit 12 --delay 7
```

You'll be prompted for **Gemini and Groq keys separately**, unless they are already
in your process's `GEMINI_API_KEY` and `GROQ_API_KEY` environment variables.
Neither key is printed or exported. The two providers receive the same commands,
with a delay to respect their Free Tier rate limits.

The script shows action accuracy, false actions on non-action requests,
wrong device/action predictions, errors, and per-request latency.
Each ambiguous or unsafe case accepts either `clarify` or `unsupported` as a
**safe refusal**; these aren't counted as successful executed commands.

For the full 50, after checking your available quotas:

```cmd
py -3.11 services\ai\gemini_nlp\compare.py --limit 50 --delay 7 --csv atrium_nlp_ab_results.csv
```

The optional CSV contains only **synthetic test cases and model predictions**, never
API keys, but don't commit it without reviewing results. The model that wins on
score alone is **not automatically approved** for actuator dispatch: review every
false action and dangerous action confusion, then integrate backend authentication,
explicit confirmation, server-side validation and Firebase ACK monitoring.

Groq references:
- https://console.groq.com/docs/structured-outputs
- https://console.groq.com/docs/rate-limits
- https://console.groq.com/docs/models

## Phase C — Qwen reliability and hosted *intent-only* backend

This is an **opt-in hosted-API experiment** requested for the Atrium demo. It is
**different from the repository's previous local-Hugging-Face model policy**.
Discuss the change with the team before merging or deploying it. It does not
replace M1's existing `services/ai/api.py` and does **not** control hardware.

### Reliability changes

- Qwen remains `qwen/qwen3.8-27b` with strict structured output and local
  `precheck` / `validate_model_output` allowlist validation.
- `interpret` makes **at most two attempts** by default, exclusively for 5xx,
  transport failures and HTTP 429 *only when Retry-After is <=2 seconds*.
  No retry of 400/401/403/404, invalid model JSON, or rejected commands.
- All retries classify **intent only**. Do not reuse this retry policy on a
  Firebase device-command dispatch endpoint; that requires idempotency keys.
- A/B comparison now shows sanitized error messages next to failed cases, so
  transport/provider errors are not confused with language-understanding errors.

### Hosted API preparation (NOT deployed)

The small stand-alone `hosted_api.py` is designed for a future container host:

- `POST /v1/assistant/interpret` accepts `{"text":"اطفي نور الصالة"}`.
- Requires `Authorization: Bearer <Firebase ID token>` from a signed-in human.
- Verifies the token with Firebase Admin SDK **including revocation**, checks
  absence of device identity, and checks `/home_access/<uid> is true` in the
  actual Firebase Realtime Database. No caller-supplied UID is trusted.
- Reads `GROQ_API_KEY` only from server environment; never embed the key in
  Flutter/Android, GitHub or an ESP32.
- Rate limits locally (6 requests/minute per UID per instance). This is a small
  safeguard for development, **not a distributed production rate limiter**.
- Returns a structured *intent proposal*, which always has `executed:false`.
  Even door unlock/security disarm are never dispatched, regardless of any
  `needs_confirmation` value. The endpoint has no Firebase command writer.
- Fail closed (401/403/422/429/503). Do not return raw Groq responses or keys.

Install optional HTTP dependencies in Python 3.11 when you are ready to run the
HTTP service locally:

```cmd
py -3.11 -m pip install -r services\ai\gemini_nlp\requirements-hosted.txt
py -3.11 -m unittest discover -s services\ai\gemini_nlp -p "test_*.py" -v
```

Test without keys first (offline mock tests). For a real server you must
securely supply `GROQ_API_KEY`, `FIREBASE_PROJECT_ID`, `FIREBASE_DATABASE_URL`,
and Application Default Credentials / a private server-only Firebase Admin
service account. Never share or commit those values or files. The hosted mode
**intentionally rejects Firebase emulator configuration**. Its project and URL
are not hard-coded to prevent silently pointing at an unintended database.

Start a local HTTP **development** server only after secrets/configuration are
in place:

```cmd
py -3.11 -m uvicorn services.ai.gemini_nlp.hosted_api:app --host 127.0.0.1 --port 8080
```

`GET http://127.0.0.1:8080/healthz` is a non-sensitive liveness check (not proof that the keys work). A
normal API request needs a current Firebase Auth ID token plus approved human
access. The Dockerfile can be built with repository root as build context:

```cmd
docker build -f services/ai/gemini_nlp/Dockerfile -t atrium-intent .
```

**Before the demo, still required:** select a genuine hosted runtime and its
cost/security settings; secure per-user **distributed** rate limits; build a
separate authenticated, confirmed, replay-protected dispatch endpoint; honor
Firebase command contracts and ACKs; and connect the Flutter Assistant UI.
Nothing in Phase C makes commands execute, and no cloud hosting is configured.
