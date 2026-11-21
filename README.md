# AI-Powered Smart Home — Architecture & Contracts v0.3 — Local HF Models

> **REVIEW DRAFT — NOT A DEPLOYED OR FULLY IMPLEMENTED APP.** This is a repository-ready architecture and contract pack that upgrades the earlier starter. Nothing is marked FROZEN until reviewed.

## What is already agreed by the team
Six members; five physical modules: door, garage, lighting, climate, security. One Flutter mobile app with live Firebase data, manual controls, all optional coursework bonuses, typed/STT NLP assistant, laptop webcam face recognition with admin-managed enrolled faces. No water leak module or independent visitor recognition hardware module.

**Course mismatch:** the attached PDF requires each student to make a hardware subsystem and app section. The 5-module/6-student arrangement needs instructor written approval.

## Team onboarding order
1. [Review Gate](docs/00-read-first.md)
2. [Scope & Owners](docs/01-scope-and-ownership.md)
3. [Architecture](docs/02-architecture.md)
4. [Decision Register](docs/03-decisions-to-freeze.md)
5. [Data/API Contracts](contracts/README.md) and [Action Matrix](contracts/device-action-matrix.md)
6. [Security/Privacy](docs/08-auth-security-and-privacy.md)
7. [Integration Acceptance](docs/09-integration-acceptance.md)
8. [Git Workflow](docs/04-git-workflow.md)

## Contract test commands
```bash
python -m pip install -r tests/requirements.txt
python -m unittest discover -s tests -v
```

## Folder owners
- `firmware/{door,garage,lighting,climate,security}`: M1–M5 respectively
- `mobile/`: M2 owns scaffold; each firmware owner builds own screen; M6 owns monitoring screen
- `services/ai/`: M1 face/backend; M2 assistant integration
- `firebase/`: M1; `contracts/`: M1+M2 co-review; `tests/`, `docs/`: M6 coordination

## Important caveats
The JSON Schema and static CI tests here **do not prove Firebase Rules are safe or correct**. The Firebase Emulator tests still must be implemented and run before deploying any proposed rules. External model/biometric behavior and real-device latency also need hardware testing. Never put service-account credentials, face photos, private embeddings or tokens into git.

Current GitHub repository has **not** been created/updated by this pack; upload after identifying/creating the destination repo.

## Local AI models policy (new in v0.3)
All AI inference is **self-hosted using downloaded Hugging Face open-weight models** on the team's laptop. **No external hosted LLM/STT/face-inference API is required**. `contracts/openapi.yaml` specifies only the **team's own FastAPI HTTP interface**, not an API to a paid model provider. Downloading packages/weights on initial setup may require internet and acceptance of model licensing or gated access; demo inference must work with pre-downloaded weights while offline from model providers.

Before implementation read [Local AI Model Policy](docs/12-local-ai-models.md), [Model Registry Template](services/ai/model-registry.example.yaml), and [AI API Contract](contracts/openapi.yaml). No exact model is selected or approved yet. Model weights are NOT to be committed to GitHub.
