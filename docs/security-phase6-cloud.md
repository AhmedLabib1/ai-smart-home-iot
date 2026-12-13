# Atrium Security Cloud Phase 6 (single ESP32)

## Behavior

- One ESP32 hosts all five modules. Security uses PIR on **GPIO 27** and the existing active buzzer/tone output on **GPIO 26**.
- The security module starts **DISARMED** on every ESP32 reboot. The PIR has a **60-second warm-up**; `arm` is rejected with `PIR_WARMING_UP` until calibrated.
- `arm`: monitor for motion. A new PIR rising edge while armed triggers a buzzer for **up to 5 seconds** and records a `motion_while_armed` event in Firebase.
- `disarm`: disable monitoring and stop buzzer immediately. `silence_alarm`: stop buzzer while keeping the system armed; motion must end and start anew for another alarm.
- The 5-second buzzer timeout is enforced in the local Arduino hardware loop, **even when internet/Firebase is down**.
- Firebase `devices/security/telemetry`: `sensors.motion_detected` and `sensors.sensor_ready`; `reported.armed` and `reported.alarm_on`; heartbeat `last_seen_ms` and `firmware_version=atrium-hub-phase6`.
- Firebase `devices/security/commands/{id}` accepts `arm`, `disarm`, `silence_alarm` via approved human accounts; device replies with immutable `acks/{id}`. Mobile controls are disabled when offline. The API does not arm automatically from legacy `settings.auto_enabled`.
- Firebase `/events/{event_id}` records `motion_while_armed`, `severity=critical` via narrow device claim. Approved humans see these events in Alerts.

## Security and reliability

- The ESP32 signs in with its **existing** Firebase device identity (`device_id=lighting`), retaining `hub_garage`, `hub_climate`, `hub_door`, and gaining only `hub_security`. Never replace it with a human/admin identity.
- `firebase/tools/enable_security_hub.py` adds/removes only `hub_security`. Never commit `secrets.h` or the Firebase service account JSON.
- Event IDs remain stable across network retries to avoid duplicate alerts after an ambiguous HTTP response. The firmware uses a bounded RAM queue: motion history is not persistent across power loss or prolonged outage.
- This is a demonstration alarm; it is not certified as a life-safety or anti-intrusion alarm. Use an appropriately powered buzzer/driver and shared GND, never power a high-current load directly from an ESP32 GPIO.

## Release checklist

1. Apply this Phase 6 patch **on top of Phase 5**. Check `git diff --check`. Run `flutter analyze`, `flutter test`, and Firebase Emulator Database/Storage tests.
2. Verify the Phase 6 Firmware in Arduino IDE **before upload**. Earlier application partition usage was 94%; if Verify reports an overflow, do not upload or erase flash until reviewing actual flash size and Partition Scheme.
3. Deploy Firebase Realtime Database Rules, then enable the `hub_security` claim on the **same** ESP32 UID. Reboot ESP32 to refresh ID token. No new Wi-Fi credentials are required.
4. In Serial Monitor (`115200`, New Line), `cloud` should report `security_telemetry_ok=true` and an increasing `security_telemetry_success_count`. Check that Lighting, Garage, Climate, Door still report healthy.
5. In Firebase Console, open `devices/security/telemetry`. `sensor_ready=false` is normal in the first 60 seconds. After that test Arm from Flutter, move near PIR, check 5-second buzzer and `alarm_on` returns `false`, matching ACK, and security event in Alerts. Test Disarm and Silence alarm.
6. Rebuild/reinstall the Android APK to show PIR warm-up status correctly (`flutter build apk --debug --dart-define=FIREBASE_CLOUD=true --dart-define-from-file=build/firebase-cloud.json`).
