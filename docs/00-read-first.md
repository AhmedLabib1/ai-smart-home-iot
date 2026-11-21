# Read this first: Architecture/Contracts Review Gate

**Status: PROPOSED, not approved for implementation/deployment.** The user confirmed the feature scope and member distribution, but device transport, Firebase security model, exact command paths, API and timeout values have not been formally approved. The documents deliberately distinguish these states.

## Workflow
1. Read `docs/01-scope-and-ownership.md` and confirm instructor acceptance of 5 hardware modules for 6 students.
2. Freeze `docs/03-decisions-to-freeze.md` as a team (ADRs). Agree on how phones reach the laptop-hosted AI service.
3. Walk through `docs/02-architecture.md` and `docs/07-sequence-diagrams.md` with every producer and consumer.
4. Validate all schemas/fixtures and their negative cases locally; then run and verify Firebase Emulator security tests before using proposed Rules.
5. Run lighting as a vertical slice: physical sensor -> RTDB -> Flutter and Flutter -> RTDB -> ESP32 ACK.
6. Only then parallelize the other modules and AI features.

A contract is FROZEN only after PR approval, its fixture tests pass, and affected hardware + mobile/AI owners confirm. No guarantee of zero integration bugs: this process aims to surface them early and manage changes predictably.

**v0.3 AI clarification:** AI model inference is local/self-hosted on laptop from Hugging Face downloadable weights; own FastAPI internal endpoints are not hosted third-party model APIs. Model IDs, licensing, benchmarks and offline proof must be completed prior to freezing. See `docs/12-local-ai-models.md`.
