# Atrium / Firebase Lighting Phase 1 (ESP32)

**Goal:** Keep all five already-tested modules running locally on the **single NodeMCU-32S**, and connect **only Living Room lighting** to the existing Firebase RTDB contract. Do **not** modify Flutter. This is an integration-test firmware, **not** the final production image.

## What the code does

- All five original module namespaces and GPIO assignments from `Atrium_Smart_Home_Local_Test.ino` are preserved verbatim.
- A separate FreeRTOS task manages Wi-Fi, verified HTTPS/TLS, NTP and Firebase Authentication. The main loop continues handling LEDs, LDRs, fan, PIR, buzzer, servo and local serial commands.
- **Publish:** `devices/lighting/telemetry` with `version`, `device_id`, `last_seen_ms`, `sensors.light_raw` (GPIO 36), `reported.led_on` (Living Room LED, GPIO 23), and `firmware_version`.
- **Read:** `devices/lighting/settings` (`auto_enabled`, `light_threshold_raw`). If `auto_enabled` is `false`, Living Room stays in Manual; if `true`, Living Room resumes LDR automation. The single threshold is used as ON threshold and `max(0, threshold-100)` as OFF threshold. Outdoor and other room settings remain local for Phase 1.
- **Receive:** pending `turn_on` and `turn_off` commands from `devices/lighting/commands`, verify fields and expiry, check for an existing ACK, then actuate the Living Room LED.
- **Respond:** write an immutable `devices/lighting/acks/{command_id}` with `completed` or `rejected`, matching existing Flutter app / RTDB rules.
- Existing local `status`, `health`, `<module> ...` commands still work. New `cloud` command shows connectivity and ACK/telemetry counters.
- The original `security` auto-off after 5 seconds is unchanged.

## IMPORTANT prerequisites

1. Arduino IDE 2.3.11, board `NodeMCU-32S`, Arduino-ESP32 by Espressif `4.0.0`, port previously `COM3`.
2. Existing libraries: `ESP32Servo`, `DHT sensor library by Adafruit`, `Adafruit Unified Sensor`. Install **ArduinoJson by Benoit Blanchon v7** with Library Manager. No additional Firebase library is required (Firebase REST HTTPS API).
3. ESP32 must connect to a **2.4 GHz Wi-Fi** network with Internet. Phone can be on the same or another network, since both use Firebase Cloud.
4. Power: servo and fan must be driven safely as before. Ensure the HC-SR04 ECHO is not sending 5V directly into the ESP32. Wi-Fi can increase transient power use; monitor resets.
5. Use a **dedicated Firebase Authentication account for lighting**, NOT your app's human/admin login, and **never put a service account JSON key on the board**.

## 1. Create a dedicated Firebase lighting device identity

In [Firebase Console](https://console.firebase.google.com/project/atrium-smart-home-iot/authentication/users):

- **Authentication > Users > Add user**. Create a NEW account for the lighting ESP32 (not your personal user). Set a unique strong password. Keep the email/password private.
- Copy that new user's **UID** from the same Authentication table.
- The account must get the custom claim **`device_id: lighting`**. The existing project's RTDB rules require this for telemetry/ACK writes and commands/settings reads.

From the project repository on an admin machine configured with **Google Application Default Credentials** for this Firebase project:

```cmd
python -m pip install -r firebase\requirements.txt
python firebase\tools\set_cloud_claims.py --project atrium-smart-home-iot THE_DEVICE_UID lighting
```

If the admin machine does not have ADC setup yet, a project admin may use `gcloud auth application-default login` after installing Google Cloud CLI. Note: `firebase login` alone is **not** the same as Google ADC. You need permission to manage Firebase Auth users/claims. The command sets the claim on the NEW device account, not on your existing Flutter user. You do not need to change RTDB rules for this Phase 1.

**Never send the device password, any Google service-account key, refresh token, or Wi-Fi password in a chat or GitHub commit.**

## 2. Set the Firebase lighting settings (manual first)

In Firebase Console > Realtime Database > Data, under **`devices/lighting/settings`**, create these child values (do NOT import JSON at the database root, and do not delete telemetry):

```json
{
  "version": "1.0",
  "device_id": "lighting",
  "auto_enabled": false,
  "light_threshold_raw": 4000
}
```

Use Boolean `false`, Number `4000`, and String values for `version` and `device_id`. The exact settings shape is permitted by `firebase/database.rules.json`. This keeps the Living Room LED under Manual control for the first Flutter test. If you prefer, an already-provisioned **admin Flutter** account can edit these settings instead.

## 3. Configure local sketch (no credentials in ZIP)

This folder includes a placeholder-only `secrets.h`. In Arduino IDE, open the `secrets.h` tab and fill your values locally:

- `WIFI_SSID`: your **2.4 GHz** Wi-Fi name.
- `WIFI_PASSWORD`: Wi-Fi password.
- `FIREBASE_WEB_API_KEY`: the Firebase Web API Key for `atrium-smart-home-iot` (Firebase Console > Project settings > General; it is a client config value, not a service-account private key).
- `DEVICE_EMAIL`, `DEVICE_PASSWORD`: the **new dedicated lighting device account** from step 1.
- `FIREBASE_DATABASE_URL`: already set to the cloud RTDB URL for your project.

Don't send the edited file to anyone. `secrets.h` is in `.gitignore` for future Git use; still visually check before committing changes.

## 4. Verify, upload, and test

1. Open `Atrium_Firebase_Lighting_Phase1.ino` in Arduino IDE and select **NodeMCU-32S** and your **COM3** port (or whichever it now uses).
2. Install ArduinoJson v7 if missing. Click **Verify**. If it fails, save/copy the error output (never send credentials).
3. Click **Upload**. Serial Monitor: **115200 baud**, **New Line**.
4. Send `cloud`. The target is:

```text
wifi=CONNECTED
ntp=SYNCED
device_authenticated=true
telemetry_ok=true
telemetry_success_count=... (increasing)
```

5. Go to Firebase Console > Realtime Database > `devices/lighting/telemetry`. You should see `firmware_version: "atrium-hub-phase1"`, fresh `last_seen_ms` timestamps every ~4 seconds, and an actual LDR reading in `sensors/light_raw`. The old `cloud-demo-fixture` sample is replaced. Shine a phone flashlight on the **indoor** LDR and check `light_raw` changes.
6. Open the existing Flutter APK in **Firebase mode**, log in with your normal **human** account (not the device account), and open Lighting. It should switch from `Sample reading / Offline` to online once telemetry is fresh. The **settings** should be received and Manual should be selected.
7. Tap the Living Room light ON, then OFF. Verify the **physical LED** toggles, and find the matching IDs under `devices/lighting/commands` and `devices/lighting/acks`. The Flutter screen should show completion only after ACK.
8. Run `status`, `health`, and test other four modules locally as before. Observe for resets when Wi-Fi and actuators operate simultaneously.

## Quick troubleshooting

| Serial Monitor symptom | Likely next check |
| --- | --- |
| `[FIREBASE] Fill secrets.h ...` | Placeholder values still present; network task was not started. |
| `wifi=DISCONNECTED` | 2.4 GHz Wi-Fi SSID/password, distance from router, power supply. |
| `ntp=NOT_READY` | Internet/DNS connection; TLS verification needs a valid clock. |
| `Sign-in failed HTTP=400` | Verify device email/password, Web API key, and Auth provider. |
| `GET ... HTTP=401/403` or `PUT telemetry HTTP=401/403` | Verify `device_id: lighting` **custom claim** is present on the dedicated account. Refresh/restart after assigning claim. |
| Fresh telemetry but `Device settings have not been received` | Add the settings record at the exact path in step 2. |
| `telemetry_ok=true` but app shows offline | Verify same project/RTDB URL, time/heartbeat, and app login mode (not Demo). |
| Manual toggle remains disabled | Check `auto_enabled: false` **Boolean** in Firebase settings and that the app has loaded settings. |
| Command is pending then times out | Look for GET commands / ACK errors; ensure device rules/claim are correct and Wi-Fi is stable. REST polling is for Phase 1 and may be slower than a permanent stream. |
| Reset / brownout when Wi-Fi connects or servo moves | Stop the test and inspect power supply / grounding. |

## Limitations before production

- Only Living Room LED and indoor LDR are wired into the *cloud contract*. Remaining LEDs, outdoor LDR, Garage, Climate, Security and Door remain under local Serial control during this phase. Next, add controlled device identity/permission policy for the other logical modules on the single physical ESP32.
- The current `device_id` rules allow one per-device claim. A **single hub serving five logical device IDs** needs an explicit reviewed extension to auth rules/claim strategy; do not simply give the hub `admin` rights or make your database publicly writable.
- Firebase REST **polling** is intentionally simple for the integration test; it is not yet push-stream production. It fetches the last 20 command keys, and an unstable connection may cause a 10s command to time out. Optimize with SSE/client or a persistent transport after acceptance.
- No local persistence for command replay across a full power loss (only idempotent lighting ON/OFF is connected). Must be solved before remotely enabling servo unlock/security disarm.
- The credentials are stored locally on the ESP32 for this test. Treat it as a prototype and protect device access; prefer proper provisioned device credentials and secure storage in the future.
- Servo target angle alone cannot prove physical door closure. The current Unified code reports door position as an **estimate**.
- This sketch has been statically checked against the project contracts but **has not** been compiled with your exact Arduino IDE nor tested on your live Firebase project or physical ESP32. You must Verify/Upload and report errors/outputs.
