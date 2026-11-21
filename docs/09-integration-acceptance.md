# Cross-team integration acceptance (must pass before release)

| Integration boundary | Positive test | Negative / failure test | Lead |
|---|---|---|---|
| Firmware -> RTDB | All five sensors publish defined `telemetry` keys and `last_seen_ms` | Wrong types and device-scoped credentials rejected | M1 + firmware |
| RTDB -> Flutter | Live updates without refresh | Missing data/offline is shown, never zero by default | M2 + M6 |
| Flutter -> RTDB -> ESP32 | Allowed command executes, ACK terminal, actual `reported` updated | Invalid action rejected; no false success while offline | M2 + device owner |
| Idempotency | Command ID executed once | Duplicate/replayed/expired command never re-triggers | all firmware + M6 |
| Settings -> firmware | Threshold change from Flutter affects actual automation | Bad/range-violating threshold rejected | M3, M4 |
| Scheduling | Test lighting on/off at controlled test times | Lost Wi-Fi, clock drift and timezone changes handled/documented | M3 + M6 |
| Auth/RBAC | Admin can manage allowed settings; user can view devices | Guest/device cross-tenant/bad user forbidden | M1 + M6 |
| NLP/STT | Two inputs with same words lead to same intent/allowlist | Ambiguous or unauthorized speech never sends command | M2 + M1 |
| Face | Consented enrolled face processed on laptop and demo event logged | Unknown/revoked/spoof attempt does not unlock | M1 + M5 |
| Alerts/FCM | In-app event and optional trusted push | Duplicate alert suppressed; unavailable push doesn't break app | M5 |
| Wi-Fi recovery | ESP32 reconnects, state refreshed | Offline UI not mistaken for command success | all firmware + M6 |
| Cisco | Gateway/IP, 3 IoT devices, 5 automation rules | Connectivity checks demonstrated | M6 + all |

## Definition of Done for a member PR
- Own feature runs locally (repro steps/screenshots or serial logs attached).
- Shared fixtures match schemas; all contract CI is green.
- No secrets, face images, or generated build files committed.
- UI handles loading/empty/error/permission denied.
- API change includes an example and consumers were notified.
- Affected integration test passed (or PR is explicitly draft and cannot merge).
- One reviewer other than author signs off; critical `contracts/` / `firebase/` changes reviewed by both M1 and M2.
