# Atrium Door Cloud Phase 5 (single ESP32)

## Mapping, manual only

- `lock`: GPIO 17 servo target **90°**, Flutter **Closed / Locked**.
- `unlock`: GPIO 17 servo target **0°**, Flutter **Opened / Unlocked**.
- Door has no reed switch or actual position sensor. `sensors.position_verified=false` and
  `reported.lock_position=unknown|locked|unlocked` describe the *estimated commanded position*.
- Servo position takes approximately 1 second in the existing local script.
  ACK `completed` occurs **after** the software's movement timer expires, but does
  **not** prove mechanical movement or physical closure.
- Keep `devices/door/settings.auto_enabled=false`; auto-lock isn't used in this phase.

## Cloud security

- One ESP32 signs in as `device_id=lighting` with additional `hub_garage`,
  `hub_climate`, `hub_door` claims. The Cloud Rules authorize only its allowed paths.
- Do not run `set_cloud_claims.py` on the hub with `device_id=door`.
- Enable the narrow claim with `firebase/tools/enable_door_hub.py`, using the
  existing lighting-device UID, after testing and deploying DB rules.
- Human commands still require an approved homeowner and a short expiration;
  the firmware validates device, action, source, ID, and expiration.

## Setup and release verification

1. Apply Phase 5 patch **after** Phase 4.2 local changes.
2. Verify Git diff, run Flutter Analyze/Tests and Firebase emulators/tests.
3. Confirm `devices/door/settings` exists, with `auto_enabled=false`.
4. Deploy the Realtime Database rules; run the admin helper with the Lighting ESP32 UID.
5. Reboot/reflash the *same* NodeMCU-32S. Verify `cloud` shows Door telemetry.
6. Confirm the Door telemetry under `devices/door/telemetry` and that old modules
   still publish. A new mobile APK is required to display servo-only status properly.
7. From Flutter send Lock then Unlock, check servo target and matching ACK.

## Flash warning

Phase 4.2 used about 94% of the current application partition. If Arduino Verify
reports program storage overflow, **stop**; check actual chip flash size and available
board Partition Scheme. Do not change partitions or erase flash blindly.
