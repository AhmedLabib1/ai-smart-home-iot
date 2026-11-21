# Scope and ownership — agreed intent with open administrative blocker

| Member | Hardware module | Primary software ownership | Must also contribute |
|---|---|---|---|
| M1 | Door: ESP32 + servo + reed switch | RTDB structure/auth/security, Python FastAPI, laptop webcam face recognition, consented face management | Door Flutter section, door firmware, server policy & contract review |
| M2 | Garage: ESP32 + ultrasonic + indicator LED | Flutter shell, navigation, auth UI, NLP/STT assistant, API integration | Garage section and firmware, contract review |
| M3 | Lighting: ESP32 + LDR + LED | Lighting UI, thresholds, automation, schedule | Sensor reporting and end-to-end lighting tests |
| M4 | Climate: ESP32 + temperature/humidity sensor + fan | Climate UI, history, charts | Climate firmware/physical tests |
| M5 | Security: ESP32 + PIR + buzzer | Security UI, alert flow, FCM integration | Security firmware and warning state tests |
| M6 | No dedicated hardware | Online/offline monitoring, simulator, QA/integration fixtures, docs/video coordination | All hardware owners help on integrated tests |

## Scope locked by user
- Five physical hardware modules, six members; **no Water Leak Detection** and **no separate Visitor Recognition hardware**.
- Assistant accepts typed text or microphone STT, extracts intent/entities, validates permitted action.
- Laptop webcam is sensor for face recognition only; Flutter admin page manages authorized people with informed consent.
- Flutter app + Firebase Auth/RTDB, FCM notifications, charts, history, dark mode, admin/user roles, scheduling.
- Model-door demonstration only, not a real door access-control solution.

## Instructor exception required
The course PDF explicitly requires **each student** to implement their own functional hardware subsystem *and* app section. A 6-person/5-hardware split currently deviates; the team must request instructor permission and preserve written confirmation. M6 documentation/QA does not inherently satisfy this requirement.
