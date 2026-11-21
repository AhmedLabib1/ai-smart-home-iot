# Contract acceptance by each team member (sign off before coding)

| Member | Confirm fields, semantics and hardware behavior | Sign-off status | Evidence PR |
|---|---|---|---|
| M1 Door & backend | door sensor actual vs servo estimate; token verifier; face enroll/delete, backend trusted commands | NOT REVIEWED | TBD |
| M2 Garage & Flutter | garage occupancy threshold; UI repository paths; text/STT commands; device ACK display | NOT REVIEWED | TBD |
| M3 Lighting | ADC raw field; LED manual/auto; schedule and timezone rule | NOT REVIEWED | TBD |
| M4 Climate | DHT readings; fan driver and hysteresis; history, chart units | NOT REVIEWED | TBD |
| M5 Security | PIR boolean; armed/disarmed; alarm event; push trigger deployment | NOT REVIEWED | TBD |
| M6 QA & Cisco | 5 devices on one project; offline, reconnect, ACK, event; Packet Tracer demonstration | NOT REVIEWED | TBD |

## Meeting sequence

1. Agree Firebase RTDB vs alternatives and deployment location.
2. Agree device IDs, paths and schema shapes by inspecting example JSON.
3. Agree who can create commands and credentials for app/devices/backend.
4. Agree online/offline, timeout, dedupe and re-connect behavior.
5. Agree AI model API, Android device reachability to laptop, consent and privacy policy.
6. Agree FCM execution location, history retention and timezone/scheduling edge cases.
7. Run `tests/` locally and Firebase Emulator rules tests (not yet included) before deploying.
8. Run first lighting physical vertical slice; link its PR and demo recording.
