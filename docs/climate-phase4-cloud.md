# Atrium Climate Cloud — Phase 4 (Single ESP32)

This phase **extends the existing Garage Phase 3 local code**. It does not change Flutter or the ESP32 Wi-Fi credentials. All 5 modules still run locally. Lighting, Garage and Climate now have Firebase bridges; Door and Security stay local.

## Hardware already tested

- DHT11: ESP32 GPIO32; Fan driver control: GPIO33.
- Do not connect a fan motor directly to a GPIO; use the previously tested transistor/relay driver, shared ground, diode and a suitable power supply as appropriate.
- Arduino IDE board: NodeMCU-32S; port COM3 if unchanged.

## RTDB settings

Create the object at `devices/climate/settings`, with JSON types exactly as shown:

```json
{"version":"1.0","device_id":"climate","auto_enabled":true,"temperature_on_c":30,"temperature_off_c":28}
```

The built-in Climate Flutter screen already supports live temperature, humidity, fan status, Manual/Automatic mode, fan ON/OFF, and the two temperature thresholds. A new APK is unnecessary if the installed app is the latest Cloud build.

Firmware publishes to `devices/climate/telemetry`:

- `sensors.temperature_c`: DHT11 temperature reading (C)
- `sensors.humidity_pct`: DHT11 humidity percent
- `reported.fan_on`: actual commanded fan GPIO state
- `firmware_version`: `atrium-hub-phase4`
- `last_seen_ms`: heartbeat on each successful telemetry upload

If the DHT11 reading is invalid, the firmware intentionally does not fabricate a measurement; the existing climate auto-control turns the fan OFF until a valid reading is available, and the Cloud telemetry heartbeat may go stale. Verify `status climate` over USB to distinguish sensor errors from Wi-Fi errors.

## Security / claims

The existing device identity has `device_id: "lighting"` and `hub_garage: true`. Phase 4 adds **only** `hub_climate: true`. It does not change the Lighting identity, the Garage capability or approved homeowner access. The hub is still not a human account. Never use `set_cloud_claims.py ... climate` on the existing ESP32 account, as that would replace its Lighting identity.

From Windows CMD, **after Firebase Emulator tests and a Cloud Rules deployment**, use the Firebase Admin JSON stored outside the repo:

```cmd
cd /d "%USERPROFILE%\Downloads\ai-smart-home-iot"
set "GOOGLE_APPLICATION_CREDENTIALS=%USERPROFILE%\atrium-private\atrium-admin.json"
python firebase\tools\enable_climate_hub.py --project atrium-smart-home-iot --uid YOUR_EXISTING_ESP32_UID
```

Reboot the ESP32 after the claim change so the board obtains a fresh ID token. Never share the JSON key or local `secrets.h`.

## Deployment order (staged, no production changes before tests)

1. Apply the Phase 4 patch to the working tree **on top of Phase 3**. Do not run `git add .` or upload secrets.
2. Keep the ESP32 on Phase 3 until you have tested new Firebase Database and Storage rules in the local Emulator.
3. Back up Cloud Realtime Database Rules and deploy only database rules to `atrium-smart-home-iot`.
4. Add `hub_climate: true` to the existing ESP32 Auth account using the Admin helper above (retain the previous Lighting + Garage claims).
5. Enter `devices/climate/settings` JSON (above) in Firebase Console, or set it using the approved Flutter Cloud user.
6. Open `firmware/Atrium_Firebase_Lighting_Phase1/Atrium_Firebase_Lighting_Phase1.ino`, ensure `secrets.h` is present but never show it; Verify and Upload via USB. No wiring changes.
7. Open Serial Monitor at 115200 baud and send `cloud` and `status climate`. Expect `climate_telemetry_ok=true` and `climate_telemetry_success_count` increasing; check that Lighting + Garage telemetry still advance.
8. Open Flutter -> Devices -> Climate. Confirm Online, temperature/humidity, fan state, threshold settings and Automatic/Manual. In Manual test Fan ON/OFF and matching Firebase ACK; in Automatic test temperature-based control safely.
9. Keep the ESP32 powered from a suitable USB supply or the laptop, with reliable 2.4 GHz Wi-Fi; a phone Hotspot can emulate the configured SSID/password as already tested.

**Acceptance criteria**: Live DHT readings, real fan control, correct `commands`/`acks`, no regressions in Lighting/Garage, roleless approved homeowners allowed, unapproved accounts denied, and no cross-device grant to Door/Security.

This is an integration-test firmware; production robustness still needs power, thermal, and sensor-failure testing.
