# Atrium Lighting: Living + Outdoor extension

**Source baseline:** ai-smart-home-iot-lightweight(2).zip and Atrium_Firebase_Lighting_Phase1.zip, uploaded in the conversation. Make a backup and compare with any later changes in your actual local repository before copying these files.

## Decision

Keep one Firebase device ID `lighting`. Preserve legacy V1 fields and actions for **Living Room**:

- `telemetry.sensors.light_raw` -> Indoor LDR GPIO 36
- `telemetry.reported.led_on` -> Living LED GPIO 23
- `settings.auto_enabled`, `settings.light_threshold_raw` -> Living automation
- `turn_on`, `turn_off` -> Living LED

Add explicitly scoped Outdoor fields/actions:

- `telemetry.sensors.outdoor_light_raw` -> Outdoor LDR GPIO 39
- `telemetry.reported.outdoor_led_on` -> Outdoor LED GPIO 14
- `settings.outdoor_auto_enabled`, `settings.outdoor_light_threshold_raw` -> Outdoor automation
- `turn_on_outdoor`, `turn_off_outdoor` -> Outdoor LED

No command parameters and no arbitrary GPIO selection. The other three LED outputs remain local only. These are backward-compatible optional additions to the repo's proposed v1 contract. They still require coordinated Firebase Rules, firmware and mobile deployment. If your team freezes v1, release this extension under a new contract version instead of silently changing a frozen contract.

## Deployment order (important)

1. **Do not share or commit `secrets.h`**, API-key screenshots, or the Firebase Admin service key. Check the local repository with `git status` and `git diff` first.
2. Deploy **updated RTDB rules** *before* new firmware or new mobile code. From the repo root with Firebase CLI logged in and project confirmed, run:
   `firebase use atrium-smart-home-iot` then `firebase deploy --only database --project atrium-smart-home-iot`. Make sure `firebase.json` points to `firebase/database.rules.json`. These additive rules still permit old Living-only telemetry and settings.
3. In Firebase Console → Realtime Database → `devices/lighting/settings` add:
   `outdoor_auto_enabled: false` (Boolean), `outdoor_light_threshold_raw: 3800` (Number). Keep `auto_enabled: false` for initial Living manual-control tests. Never delete existing settings or telemetry.
4. Keep your **existing local `secrets.h`** next to the firmware `.ino`, unchanged. Build and upload the updated firmware using NodeMCU-32S. Keep Hotspot active. In Serial Monitor, run `cloud` and `status lighting`; verify `telemetry_success_count` rises and `firmware_version` becomes `atrium-hub-phase2`.
5. Watch Firebase `devices/lighting/telemetry`: confirm both `light_raw` and `outdoor_light_raw` change independently with each LDR; both `led_on` and `outdoor_led_on` report the corresponding physical LED states.
6. Run `flutter analyze`, `flutter test` then `flutter build apk --release` from `mobile/`; install the **new** APK on the phone. The old APK will not show the Outdoor control.
7. In Flutter Lighting page, with both automatic flags false, toggle Living ON/OFF and Outdoor ON/OFF separately. Each command should get a matching ACK, and only its intended LED should change.
8. In the **new Flutter APK**, use the single **Operating mode · both LEDs** control to switch both zones to Automatic. Shine a flashlight on each LDR: its own LED should respond. Switch back to Manual for independent Living/Outdoor ON/OFF commands. Both modes must update from Flutter without using Firebase Console.

## Data contract / notes

- The two LDR numbers are raw 12-bit ADC values (0..4095), not lux; higher ADC meant darker on the hardware wiring previously tested. Confirm this after upload.
- Live telemetry is published every ~4 seconds, settings polled every ~8 seconds, commands polled every ~0.9 seconds; updates are not millisecond-instantaneous.
- New keys are optional in RTDB rules during rollout; the new Flutter screen says **Not reported** until firmware publishes Outdoor data.
- The existing Schedule page is still only a UI prototype; the Phase-2 firmware does not execute schedule instructions. Do not claim it is operating real LEDs.
- Approved humans have equal settings/command permissions. Device identity retains `device_id: lighting` claim. No Firebase Admin key is needed on ESP32. Before deploying the role-free rules, approve existing human UIDs; see [Role-free homeowner setup](roleless-home-access.md).
- The older firmware does not understand `turn_on_outdoor`; installing the app without uploading Phase-2 firmware will cause those commands to time out.
- Known limitation: one `HomeDevice.lighting` pending-command slot covers both LEDs, so Flutter serializes manual actions. That is safer for this demo than simultaneous untracked commands.

## Rollback

If any part fails: switch back to the previous APK and known-working firmware; because old fields/actions remain valid, old Living-only operation still works with the extended rules. Preserve the existing settings and avoid writing fake telemetry from the Firebase Console while the ESP32 is connected.
