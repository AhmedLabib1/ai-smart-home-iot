# Atrium Qwen API - Vercel

Isolated intent-only deployment snapshot. `app.py` preserves the local API routes and authorization checks. No hardware dispatch.

Required server-side environment variables: `FIREBASE_PROJECT_ID`, `FIREBASE_DATABASE_URL`, `FIREBASE_SERVICE_ACCOUNT_JSON` (the entire JSON document, not a file path), `GROQ_API_KEY`. Do not commit any credentials.

Use the FastAPI preset, no custom build or start command. Deploy only this folder.

GET `/healthz` is public; POST `/v1/assistant/interpret` requires an approved human Firebase ID token. The health check alone does not verify Firebase or Groq. The existing limiter is per-instance, not distributed.
