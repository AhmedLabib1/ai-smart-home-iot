# Proposed system architecture v0.3 (review needed)

```mermaid
flowchart LR
  U[Flutter authenticated user] -->|Firebase Auth| A[Firebase Authentication]
  U <-->|Live reads, manual commands, settings| R[Firebase RTDB]
  U -->|ID token + text/face admin requests| P[FastAPI on laptop]
  P -->|Verify Firebase ID token, enforce policy| A
  P -->|Trusted AI/face commands| R
  W[Laptop webcam] -->|Consented frame capture| P
  P -->|Protected face template store| F[(Restricted biometric store)]
  R <-->|Scoped credentials + Wi-Fi| E[ESP32 x5]
  E <--> H[Sensors and actuators]
  R --> N[Alert and optional FCM worker]
  N --> U
```

**Direct Flutter manual control** must not rely on laptop availability. AI face/NLP features **do** require the laptop FastAPI service, which is an explicit dependency for the demo. Do not put Firebase Admin SDK credentials into Flutter or firmware. Only backend can create `source=face` / `source=assistant` commands. M1 must restrict trusted credentials to laptop and use TLS for sensitive enrollment uploads.

## System boundaries
- Flutter: Firebase Auth, UI state, RTDB listeners, manually issued allowed commands, admin settings, responsive errors. Firebase calls in service/repository classes, not widgets.
- ESP32: authenticated, scoped RTDB client; publish telemetry/heartbeat; listen for commands; validate expiry/idempotency and allowed device actions; write terminal ACK.
- RTDB: live readings, settings, append-only commands, ACKs, alerts; least privilege rules. Do not use RTDB as unbounded video/image archive.
- FastAPI: verifies Firebase tokens & roles, runs NLP and face model locally, validates commands; only trusted service writes AI/face commands; face enrollment/deletion, audit without raw frames.
- Camera: only laptop webcam, started by an explicit authorized demo action, not continuous nonconsensual monitoring.
- FCM: a trusted trigger is required for push notifications; choose a deployment strategy before implementing. RTDB listener alerts work even without optional push.
- Schedules: proposed on-device lighting schedule uses NTP and `Africa/Cairo`; handle DST or adopt UTC-event execution before declaring done.

## Failure policy (proposed)
- RTDB / Wi-Fi offline: firmware uses local safe defaults for automation, queues no expired remote commands; Flutter shows stale readings/Offline.
- Laptop offline: manual Flutter/RTDB control continues; assistant/face actions show unavailable, never claim success.
- Command timeout: Flutter shows `No confirmation`, not `Completed`; do not auto-retry sensitive lock/unlock or alarm commands.
- Restart/reconnect: terminal ACK and retained last-command ID prevent accidental repeat within retention window. State persistence must be validated on reboot.
- All timestamps UTC epoch ms; user-facing schedule zone `Africa/Cairo`.

## Local inference model runtime — clarified v0.3
- `FastAPI` is an **internal team-owned API** hosted on the laptop, not a paid AI provider endpoint.
- Download/verify appropriately licensed Hugging Face model weights and tokenizer/processor artifacts during **environment setup**; load pinned local copies at runtime. Runtime inference must not make a hosted inference call.
- `NLP`: locally loaded model converts text to structured intent/entities; deterministic validation & device/action allowlist remain mandatory.
- `STT`: locally loaded speech-to-text model transcribes audio, then calls the exact same intent interpretation flow as typed text. Audio comes to `POST /assistant/transcribe`; no cloud transcription provider.
- `Face`: locally loaded detection/embedding/anti-spoofing components process **consented** camera frames from the laptop webcam; protect biometric templates; deny/inconclusive by default for the demonstration lock.
- Internet is permitted to install dependencies and download weights initially. No public AI inference endpoint required for normal demo operation. Firebase still requires network connectivity.
- Run resource benchmark (CPU/GPU RAM, latency, Arabic/Egyptian commands, recognition error rates, concurrent Flutter users) on the actual laptop before freezing model IDs and sizes.
