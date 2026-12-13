# Atrium · AI Smart Home IoT

Atrium includes a standalone demo and a Firebase-connected home for the five smart-home subsystems. Use the Emulator Suite for local integration tests or the shared cloud project for connected devices.

## Run

Use Flutter with Dart 3.12.2 or later and an installed Android SDK.

```console
flutter pub get
flutter devices
flutter run -d emulator-5554
```

In Android Studio, start your virtual phone in **Device Manager**, select it in the Flutter device menu, and run **main.dart**. Use the device ID shown by `flutter devices` if it differs. Choose **Enter demo** or sign in with `demo@atrium.example` and `AtriumDemo`. The account is a fictional administrator and provides no actual authentication or authorization.

## Firebase Emulator

Start Auth and Realtime Database from the repository root using the local setup in [M1's Firebase handoff](../firebase/FLUTTER_HANDOFF.md). Create a local email/password account and approve its UID with `set_emulator_claims.py UID human`. In the Realtime Database Emulator UI, add a reading at `devices/lighting/telemetry` using the [lighting telemetry example](../contracts/examples/telemetry-lighting.json). Set `last_seen_ms` to the current UTC epoch milliseconds if you want the displayed timestamp to reflect the test run.

Launch the Android debug build from `mobile/`:

```console
flutter run -d emulator-5554 --dart-define=FIREBASE_EMULATOR=true
```

Use the actual device ID shown by `flutter devices`. In Android Studio you can add `--dart-define=FIREBASE_EMULATOR=true` to the Flutter run configuration's additional arguments. The app reaches Auth on `10.0.2.2:9099` and RTDB on `10.0.2.2:9000` for the `demo-smart-home` project. Sign in with the local account and change the reading in the emulator UI to see the Lighting page update. Use a device identity or a simulator that publishes a current heartbeat and acknowledges commands to test the controls.

## Firebase Cloud

Set up the [shared Firebase project](../firebase/README.md#shared-online-project) and register the Android app. Copy the Android SDK configuration values from the project's `google-services.json` and the URL from the Realtime Database console into `build/firebase-cloud.json` under `mobile/`. The `build/` directory is ignored by Git. Use the app's `mobilesdk_app_id` and `current_key` for package `com.example.ai_smart_home`.

```json
{
  "FIREBASE_PROJECT_ID": "Android SDK configuration project_id",
  "FIREBASE_APP_ID": "Android SDK configuration mobilesdk_app_id",
  "FIREBASE_API_KEY": "Android SDK configuration current_key",
  "FIREBASE_MESSAGING_SENDER_ID": "Android SDK configuration project_number",
  "FIREBASE_DATABASE_URL": "HTTPS URL shown in the Realtime Database console"
}
```

```console
flutter run --dart-define=FIREBASE_CLOUD=true --dart-define-from-file=build/firebase-cloud.json
```

In Android Studio add both flags to **Additional run args** in the Flutter run configuration. Select one Firebase environment per build. Sign in with an approved Firebase Authentication account (no human role required). Use SDK client configuration only in this file. Keep passwords and service account credentials in the operator's environment.

- Home, Devices and Device monitoring read all five device telemetry paths. Alerts shows the latest 100 Firebase events. The text assistant answers supported status questions from live readings.
- A control requires a connected device with a current heartbeat. Garage and fan controls also require Manual mode. The app sends an immutable command tied to the signed-in UID, waits up to 10 seconds for that command's device ACK, and displays output state from telemetry. An expired command is never resubmitted automatically. The shared cloud sample `cloud-demo-fixture` is displayed with controls disabled.
- Every approved human account can send manual commands (including unlock/disarm) and edit settings. The Lighting Operating Mode changes **both** Living and Outdoor between Manual and Automatic; each manual LED switch remains independent. A device must be online to save its settings. Unapproved accounts cannot control the home.
- The Firebase contract contains the latest climate reading. The chart collects readings during the current app session. Alert read status and chat are session-local, and profile and appearance preferences stay on the phone. Door enrollment needs the face-access service. **Enter demo** opens the standalone simulator and its demo controls.

## Demonstrate

1. **Home** shows temperature, humidity, device connections, security status and recent activity. Open any device or try the lights shortcut.
2. Under **Settings → Demo controls**, tap **Leave**. The garage becomes available and its LED turns off in automatic mode. Open **Devices → Garage**, select **Manual**, and toggle the parking LED. The sensor and LED can now report different states.
3. Set **Failed**, **Rejected** or **Timeout** in **Demo controls**. A manual command displays feedback while the last reported actuator state stays intact. A missing acknowledgment times out after 10 seconds.
4. Tap **Room temperature** in Demo controls to try **32°C**, **29°C**, then **26°C**. With the initial 30°C/28°C thresholds the fan turns on, stays on, then turns off. Open **Climate → View history** for simulated temperature and humidity charts.
5. Tap **Trigger** under **Motion detection** while armed. The buzzer and an unread alert appear. Open the alert, mark it read, navigate to Security and silence the alarm. Clear motion before triggering a new motion event.
6. In **Front door**, compare the reed-switch reading with the servo position. Use **Auto-lock** to edit the delay or open **Authorized people** to add or revoke a fictional profile.
7. Under **Demo controls → Device connection**, disconnect a device. Inspect the offline state and last heartbeat in **Devices → Device monitoring**. Reconnect to restore telemetry. Try a status question in **Assistant**. Command phrases preview actions.
8. A fresh install starts in light mode. Switch themes in **Settings → Appearance** and restart to check persistence. **Reset demo data** restores mock devices, activity, profiles, command outcomes and chat. Theme, display name and notification preferences stay saved.

## Verify

```console
flutter pub get
dart format lib test
flutter analyze
flutter test
flutter build apk --debug
```

The Android APK is written to `build/app/outputs/flutter-apk/app-debug.apk`.

See [Foundation and integration notes](FOUNDATION.md) for demo policies and service boundaries.
