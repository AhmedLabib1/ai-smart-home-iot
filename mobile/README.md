# Atrium · AI Smart Home IoT

Atrium is the standalone Flutter demo for the five smart-home subsystems. Open the `mobile/` folder in Android Studio, choose an Android emulator, and run `lib/main.dart`. The app runs locally with no server, account setup, hardware, or model downloads.

## Run

Use Flutter with Dart 3.12.2 or later and an installed Android SDK.

```console
flutter pub get
flutter devices
flutter run -d emulator-5554
```

In Android Studio, start your virtual phone in **Device Manager**, select it in the Flutter device menu, and run **main.dart**. Use the device ID shown by `flutter devices` if it differs. Choose **Enter demo** or sign in with `demo@atrium.example` and `AtriumDemo`. The account is a fictional administrator and provides no actual authentication or authorization.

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
