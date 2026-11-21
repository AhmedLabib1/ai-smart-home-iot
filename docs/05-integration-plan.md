# Integration-first milestones

M0. **Scope/ADR reviews**: instructor exception, Firebase transport/auth, schema paths, command lifecycle, laptop-to-phone network access, FCM trigger, schedules all agreed and signed.

M1. **Mocks before hardware**: Flutter UI renders fixture telemetry; FastAPI returns mock interpretation; test suite checks accepted/rejected samples; every owner demonstrates reading same JSON paths.

M2. **First vertical slice (Lighting)**: real LDR value -> ESP32 -> RTDB -> live Flutter; app `turn_on/turn_off` -> RTDB -> ESP32 LED -> terminal ACK + reported state; Wi-Fi down/reconnect and timeout tested.

M3. **Five hardware modules**: door/garage/climate/security use same transport and tests, with independent owners and no direct dependence on laptop AI.

M4. **AI integrations**: text and STT same intent pipeline, authenticated FastAPI, role/confirmation, model-door webcam demo, consented authorized face CRUD and deletion.

M5. **Optional bonuses + submission**: FCM trigger, charts/history, dark mode, scheduling, roles; Cisco at least 3 simulated IoT devices + five automation rules + valid addressing; report, GitHub code, demo.

**Weekly integration ritual:** M6 hosts 15–20 minute joint demo with M1/M2 and module owner; log broken boundary as an issue with steps, actual/expected, responsible owner, failing fixture and recovery PR. Never let integration work accumulate until the end.
