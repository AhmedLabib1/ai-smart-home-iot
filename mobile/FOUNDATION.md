# Atrium Flutter foundation

The welcome flow and five-tab shell host Home, Devices, Assistant, Alerts and Settings. Nested routes share the same controller and keep the navigation bar visible. The app starts in light mode for a fresh install. The warm themes use the supplied palette and four packaged interior JPGs. Color, spacing, navigation, photo overlays, forms and device surfaces live in `lib/core/theme` and `lib/core/widgets`. The photographs are decorative. The temperature gauge, history charts and schedule timeline draw from telemetry or the current settings draft. Tab scroll state, chat and alert filters are retained while navigating.

| References | Reach them in the demo |
|---|---|
| 01–03 | Launch, Home and Devices directory |
| 04–10 | Device details, Lighting → Edit schedule, Climate → View history |
| 11–15 | Alerts, Devices → Device monitoring, Assistant, Settings → Authorized people → Add person |
| 16–20 | Settings, Edit profile, Notifications, Appearance, Demo controls |
| 21 | Front door → Unlock confirmation sheet |
| 22 | Set Timeout, send a garage LED command in Manual, then disconnect Garage |
| 23 | Open an event in Alerts |
| 24–26 | Settings → Assistant, About Atrium, and Front door → Auto-lock |

## Data flow

- `data/models` contains immutable request and ACK records, telemetry, and device settings. Device IDs, sensor fields, actuator fields and actions use contract names. `AutomationSettings.toJson()` writes only the settings keys allowed for each device.
- `DeviceRepository` supplies a telemetry stream. `CommandRepository` submits a request and resolves with its separate terminal ACK, or no ACK. `HomeRepository` exposes settings, history and activity, and `PeopleRepository` provides enrollment metadata. `AssistantService` is the replaceable response boundary.
- `HomeController` projects telemetry, heartbeat age, in-flight requests and recent failures for the UI. It validates the ACK's device, command ID and time window. A completed ACK confirms the request, while only telemetry drives what the app reports about an actuator. Pending and timeout are UI states.
- `MockDeviceRepository` implements the shared ports and runs device automation. Only the demo scenario screen calls its sensor and connection controls. `LocalPreferences` uses Android local preferences for theme, display name and notification toggles. Toggles control in-app banners. Events still appear in Alerts.
- Demo devices, alerts and read markers, people, errors and chart samples are stored in memory. Chat clears at logout. Alert titles/details and person roles are display models. They add no fields or enum members to the shared transport contracts.

## Simulated device policies

- **Door** uses a reed switch and an independent servo position. An unlocked door auto-locks after the configured delay only while closed. Unlocking a closed door starts the delay and opening cancels it. Both manual actions require confirmation.
- **Garage** treats distance less than or equal to the configured threshold as occupied. Auto mode follows occupancy. Manual mode keeps the LED independent and automation immediately reconciles when enabled. The demo uses a 30 cm default pending hardware calibration.
- **Lighting** follows the proposed M3 reference in `firmware/lighting/automation.py`. The enabled schedule takes priority over the LDR; manual changes hold until the next observed automation edge or settings save. The LDR turns on below threshold and off at threshold + 50 raw ADC points. A schedule's on time is inclusive and its off time is exclusive. Overnight schedules are supported. `lighting_automation.dart` applies the documented modern Egypt DST rule for Africa/Cairo independently of the phone's time zone. Review that rule if production timezone law or firmware behavior changes. The demo continues the lighting scheduler across a simulated disconnection and publishes on reconnect.
- **Climate** turns the fan on at or above ON and off at or below OFF and retains its previous state in between. Firmware policy rejects manual changes in automatic mode. History is seeded locally and updated by simulated readings.
- **Security** latches the buzzer on armed motion. Silencing preserves arming and a new motion edge can trigger the buzzer again. Disarming stops the alarm. Motion while disarmed creates activity without triggering a buzzer.
- **Connections and ACKs** use a one-second heartbeat and a 12-second freshness window for this demo. Disconnect simulates an already expired heartbeat while keeping the last reported values visible. Command scenarios apply to new manual requests and use a 10-second expiry. Settings changes are separate from commands. The simulator validates the action, freshness and mode again before applying a delayed command.

## Firebase integration

`FirebaseClient` opens a `FirebaseHomeRepository` for the signed-in Firebase user. Both the cloud and Emulator modes use the same repository. It observes each device's telemetry and settings and the latest 100 alerts, submits manual requests with the user's Firebase UID, and validates the matching terminal ACK against the request and its expiry. Device heartbeats gate control, and telemetry remains the source of the displayed actuator state. The demo uses separate in-memory services.

## Hardware and service integration

1. Validate physical behavior with an authenticated ESP32 publishing each device's heartbeat and responding to allowed manual commands. Confirm hardware behavior with the firmware owners.
2. Define durable alert read state and climate-history storage if needed. Firebase mode currently collects climate chart points in memory while observing the live feed.
3. Connect the authenticated FastAPI assistant and door enrollment services when available. The in-app assistant currently handles supported status questions from the selected repository. Device actions are sent from the device controls.
4. Use a trusted notification producer for push delivery. The app currently displays the Firebase alerts feed in-app.
