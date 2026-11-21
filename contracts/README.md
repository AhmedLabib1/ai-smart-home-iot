# Contract source of truth — PROPOSED v0.3

Do not implement to memory, screenshots, or arbitrary JSON keys. The `schemas/*.v1.schema.json`, `examples/`, `openapi.yaml`, and `device-action-matrix.md` are the shared interface specification. Before changing a field, open an ADR/PR and review with both the producer and consumer.

- Names: `door`, `garage`, `lighting`, `climate`, `security` only. Water-leak and visitor hardware are out of scope.
- Paths: `/devices/{id}/telemetry`, `/settings`, `/commands/{cmd_id}`, `/acks/{cmd_id}`. Alerts: `/events/{event_id}`.
- UTC timestamps use **milliseconds**; do not mix seconds and milliseconds. Device heartbeat should use NTP-synchronized clocks, checked for skew. UI uses a local timeout and does not mistake commands for completion.
- `device-command.v1` intentionally has **no parameters field**: all V1 actions are parameterless; RTDB may omit empty `{}` nodes. Parameters exist only in the AI interpretation API. Future action parameters require a reviewed v2.
- A command is **immutable** and always starts `pending`; device writes a separate immutable ACK (`completed|failed|rejected`). App timeouts are derived, not written into commands.
- Client manual commands (`source=manual`) are constrained by Firebase Rules; AI or face commands are written only by the trusted AI service **after verifying an ID token and policy**.
- Device/actuator states and sensor readings use `telemetry`, not command fields. Servo target is not physical proof of lock success.
- Thresholds live in `settings` and firmware applies them; do not hardcode business thresholds.
- Schemas validate structure; they do not replace Security Rules, device-scoped auth, or per-action policy checks.
- `openapi.yaml` is a proposed API. Only marked APPROVED once M1/M2 and consumer owners sign off.
- Do not store raw face images or embeddings in RTDB, logs, PRs, or tests; mock persons only in public fixtures.

## Mandatory review gates
1. Validate fixture schema + negative tests in CI.
2. Run Firebase Emulator **security tests** before publishing real RTDB rules. This package does not claim emulator verification.
3. Confirm Flask/FastAPI network reachability from physical Flutter phone to laptop, if used.
4. Sign off ACK/deduplication, timeouts, Wi-Fi reconnect, offline/expiry semantics with firmware members.

## Local model boundary (v0.3)
`openapi.yaml` describes only the team's own FastAPI on a laptop. AI inference uses local downloaded HF weights. `/assistant/transcribe` accepts audio and returns text, which then uses `/assistant/interpret` and the existing command validation workflow. The Flutter client never calls a paid model provider. See `docs/12-local-ai-models.md`.
