# ADR decision register — 2026-11-21

**Statuses:** `USER AGREED` = scope already chosen; `PROPOSED` = needs team confirmation; `BLOCKED` = external approval needed; `FROZEN` = approved by relevant owners with passing tests. The values below are NOT all signed off.

| ID | Question | Proposed / known answer | Status | Owner/reviewers |
|---|---|---|---|---|
| D01 | Hardware modules | door, garage, lighting, climate, security; no sixth | USER AGREED, course exception BLOCKED | whole team/instructor |
| D02 | Mobile app | One Flutter app, device section per hardware owner | USER AGREED | M2 + all |
| D03 | Cloud DB | Firebase Realtime Database for live/status/settings/commands | PROPOSED | M1+M2 |
| D04 | Auth | Email/password Firebase Auth; admin/user custom claims; per-device credentials with device claims | PROPOSED | M1+M5 |
| D05 | IDs and casing | lowercase snake_case ID: `door`, `garage`, `lighting`, `climate`, `security` | PROPOSED | M1+all firmware |
| D06 | Command flow | Immutable command (`pending`) + separate immutable terminal ACK | PROPOSED | M1+all firmware+M2 |
| D07 | Commands lifetime | Expire 10 seconds after creation; no replay on reconnect | PROPOSED | M1+M2+all firmware |
| D08 | Heartbeat | `last_seen_ms`, recommended 10 s publish, 30 s offline threshold | PROPOSED | M6+all firmware |
| D09 | Clock | UTC milliseconds via NTP, explicit skew check | PROPOSED | firmware owners |
| D10 | Threshold config | Under `devices/{id}/settings`, not firmware constants | PROPOSED | M3+M4+M1 |
| D11 | Scheduled actions | Lighting schedule local time zone `Africa/Cairo` via on-device scheduler | PROPOSED; DST review needed | M3 |
| D12 | Door semantics | Servo lock position estimate distinct from reed-switch actual door position | USER AGREED CONCEPT | M1 |
| D13 | Face recognition | Laptop webcam; Flutter authorized faces management; prototype door only | USER AGREED CONCEPT | M1+M2 |
| D14 | Face retention | Photos removed after enrollment; protected embeddings; delete-on-revoke | PROPOSED | M1 |
| D15 | Text / STT | Both normalize to identical intent and validated action | USER AGREED CONCEPT | M2 |
| D16 | Security commands | Door unlock admin-only; assistant confirmation for sensitive commands | PROPOSED | M1+M2+M5 |
| D17 | FCM trigger | Choose trusted cloud trigger vs laptop service availability | OPEN | M5+M1 |
| D18 | Laptop service reachability | Flutter phone → laptop FastAPI on same LAN via secured development endpoint | PROPOSED; network test needed | M1+M2 |
| D19 | Environment | Emulator/dev project; one Firebase demo project for final app+ESP32 | PROPOSED | M1 |
| D20 | Git | Monorepo, `main`/`develop`, six member branches + short-lived tasks, protected PR | PROPOSED | M1+M2+M6 |
| D21 | Error and retry | `completed/failed/rejected` immutable ACK, timeout UI-only, no silent retries | PROPOSED | M2+firmware owners |
| D22 | Firebase Security Rules | Deny-by-default, role/device-scoped, tested in emulator before deployment | PROPOSED | M1+M6 |

| D23 | AI inference location and provider | **User agreed:** local/self-hosted weights downloaded from Hugging Face; internal FastAPI endpoint only, no hosted AI inference service | USER AGREED | M1+M2 |
| D24 | Exact HF model IDs, revisions, license and disk/VRAM budget | Each task pins model ID + immutable revision/hash + verified license; test on actual laptop | PROPOSED | M1+M2 |
| D25 | Local STT contract | Flutter captures audio; uploads to owned FastAPI `/assistant/transcribe`; STT then same `/assistant/interpret` flow | PROPOSED | M2+M1 |
| D26 | Model file storage | No weights, tokens, audio, face photos or face embeddings in repo; model manifest documented and local cache ignored by git | PROPOSED | M1+M2 |
| D27 | AI demo offline behavior | Pre-download all required models; no hosted inference calls. Firebase stays online for device commands | PROPOSED | M1+M2+M6 |

## Freeze rule
For each decision, write a small PR linked to a ticket; assign the relevant producer and consumer to review. Update fixtures, schema, documentation and tests in **the same PR**. Mark FROZEN only with linked evidence. For breaking changes use a new version; do not silently rename fields.

