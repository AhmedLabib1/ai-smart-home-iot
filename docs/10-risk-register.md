# Early risks and mitigations

| Risk | Why it matters | Mitigation / gate |
|---|---|---|
| 5 hardware for 6 students | Conflicts with PDF every-student hardware clause | Seek instructor's written approval before final plan |
| Laptop Python API unavailable to phone | Localhost on phone is not laptop; unsafe HTTP for biometrics | Agree demo LAN/HTTPS host and test with a real phone before implementation |
| Service running only on laptop | AI unavailable if laptop offline; FCM cloud trigger undefined | Manual RTDB controls independent; define FCM deployment separately |
| Direct RTDB writes from ESP32 | Weak per-device auth can expose all device data | Per-device claims/credentials, emulator tests, deny-by-default rules |
| Command replay | Old unlock/arm actions may execute on reconnect | IDs, short expiry, NTP check, dedupe persistence; no sensitive auto retry |
| Servo angle mistaken for door closed | Unsafe assumptions | Reed sensor for `door_closed`; `lock_position` estimated only |
| Alerts unlimited growth | RTDB cost/performance | Bounded retention and event cleanup policy before deployment |
| AI model hallucinated action | Wrong device could be switched | Strict action matrix and confirmation gates; model never writes raw paths |
| Face recognition false positives | Demo door unlock risk | Liveness, admin oversight, threshold tests, prototype only, no raw template logging |
| Schedules cross DST | Local scheduled times can shift | Test Cairo timezone/DST behavior; freeze algorithm, document limits |
| Long-lived member branches | Merge conflicts at final week | Early vertical slice, frequent PRs, task branches from `develop` |
| Physical pin/wiring mismatch | Hardware and firmware disagree | Pin map signed by hardware owner + photo/wiring diagram before implementation |
