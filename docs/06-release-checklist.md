# Release gate (all checks required)

- [ ] Instructor accepts five physical hardware modules for six members in writing (otherwise plan must change).
- [ ] Architecture decision register reviewed; any blocking items resolved and marked FROZEN with PR links.
- [ ] Flutter and all five ESP32 devices point to same demo Firebase project, and test/dev are isolated.
- [ ] All hardware modules have a real sensor + actuator, show live sensor data, manual control, local automation and settings read from Firebase.
- [ ] Firebase Auth login/logout, admin vs user and device-scoped rules validated with emulator allow/deny cases.
- [ ] Command expiry, dedupe, immutable terminal ACK and offline UI behavior tested for all modules.
- [ ] Face recognition on laptop webcam restricted to consented model-door demo, protected authorized persons and tested revocation.
- [ ] Text+STT both use same intent/action matrix; invalid/ambiguous sensitive actions never execute by guessing.
- [ ] FCM trigger, multi-sensor charts, dark mode, roles, scheduling and sensor history shown in app.
- [ ] Cisco `.pkt`: >=3 IoT devices, >=5 automation rules, router and correct static/DHCP addressing.
- [ ] Report PDF: architecture, wiring per module, topology, protocol choices, Firebase structure/rules, screenshots, automation and ownership.
- [ ] Demo video covers wiring, live readings, actuator command, cloud, reconnect, login, alert, threshold changed in app and actuator response.
- [ ] GitHub Flutter source and firmware code with clear functions and comments; private test credentials supplied safely to instructor, **not committed**.
