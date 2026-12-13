# Atrium Garage Cloud — Phase 3 (Single ESP32)

This patch extends the already-working `lighting` Firebase integration without replacing its account or secrets.

## Hardware

* One existing ESP32: garage Ultrasonic GPIO18 TRIG, GPIO19 ECHO, parking LED GPIO25.
* Living GPIO23 / Outdoor GPIO14 and other modules retain their original functionality.
* Keep the ultrasonic ECHO safely level-shifted to 3.3V; avoid driving an ESP32 GPIO with 5V.

## Firebase

`devices/garage/settings`:

```json
{"version":"1.0","device_id":"garage","auto_enabled":true,"garage_distance_threshold_cm":15}
```

When running Phase 3, the ESP32 publishes `devices/garage/telemetry`:

* `sensors.distance_cm` and `sensors.occupied` — latest valid ultrasonic reading.
* `reported.indicator_on` — actual GPIO25 output state.
* `last_seen_ms` — real timestamp.
* `firmware_version` — `atrium-hub-phase3`.

It reads Garage settings, consumes `devices/garage/commands`, applies manual ON/OFF only in Manual mode, and writes immutable terminal ACKs under `devices/garage/acks/<id>`. If ultrasonic measurement is invalid, no fabricated telemetry is published and the Garage heartbeat stops updating until a valid reading returns. Firebase Commands have short expirations and must be tested over a reliable Wi-Fi connection.

## Single-ESP32 authorization — important

The existing account has custom claim `device_id: "lighting"`. **Do not run `set_cloud_claims.py ... garage` on that same account.** It would replace the Lighting claim and break the working integration.

The patch adds a narrow capability `hub_garage: true` alongside the existing `device_id: "lighting"`, with Firebase Rules updated to permit exactly Lighting + Garage. Accounts with a plain Lighting claim or a Garage-only claim keep their old permissions; the hub is **not** a human homeowner and cannot change settings or issue client commands.

After emulator tests pass and Rules are deployed, on the admin PC:

```cmd
cd /d "%USERPROFILE%\Downloads\ai-smart-home-iot"
set "GOOGLE_APPLICATION_CREDENTIALS=%USERPROFILE%\atrium-private\atrium-admin.json"
python firebase\tools\enable_garage_hub.py --project atrium-smart-home-iot --uid YOUR_EXISTING_LIGHTING_DEVICE_UID
```

Choose the **ESP32's existing Firebase Authentication UID**, not the Flutter homeowner UID. Never publish the admin JSON, device password, refresh token, or local `secrets.h`. Reboot the ESP32 after changing claims: a newly issued ID token must contain `hub_garage`. Previous screenshots exposed the device password, so rotate the exposed device and Wi-Fi credentials and update `secrets.h` securely.

## Deployment order

1. Back up any uncommitted changes and apply the Phase 3 patch on the current local branch. It updates only Firmware, Firebase Rules, emulator tests, new helper, and this documentation.
2. Start the Firebase Emulators (`auth,database,storage`) and run `npm.cmd --prefix firebase/tests test` and `npm.cmd --prefix firebase/tests run test:storage`. Stop on a failure.
3. Back up the currently deployed Realtime Database Rules. Deploy only the database Rules with `firebase deploy --only database --project atrium-smart-home-iot`.
4. Apply `hub_garage: true` to the existing Lighting device user with the above admin command.
5. In Arduino IDE, open the **existing** sketch at `firmware/Atrium_Firebase_Lighting_Phase1/Atrium_Firebase_Lighting_Phase1.ino`; retain the local, ignored `secrets.h` and select NodeMCU-32S + COM3. Verify then Upload. Open Serial Monitor at 115200, send `cloud`.
6. Confirm lighting telemetry **still updates** and garage `firmware_version: "atrium-hub-phase3"`, `distance_cm`, `occupied`, `indicator_on`, and `last_seen_ms` are present and updating in Firebase.
7. In the already installed **Cloud** Flutter APK, open Garage. Use **Automatic** for ultrasonic-driven parking indicator, or **Manual** for indicator ON/OFF commands; inspect `/devices/garage/commands` and `/devices/garage/acks`.
8. If writes return `PERMISSION_DENIED`, verify both the new Rules and the hub custom claim, then reset the ESP32 to refresh its token. Reverting to Phase 2 firmware is safe if you need a Lighting-only fallback.

This is an integration-test firmware, not hardened production firmware. The original README in `firmware/Atrium_Firebase_Lighting_Phase1/` describes the earlier Lighting-only phase and may contain outdated version references.
