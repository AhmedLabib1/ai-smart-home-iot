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

## Replacing the demo services

1. Inject Firebase Auth session and role data at app composition in `lib/main.dart`, replacing the local login boundary. Resolve home membership and permissions in live authorization.
2. Read `/devices/{id}/telemetry` from RTDB through `DeviceRepository`. Bind validation and writes to `/devices/{id}/settings` through `HomeRepository`, and project supported `/events/{event_id}` records into activity. Define durable read state and climate-history storage with the team.
3. Implement a command adapter that creates immutable requests at `/devices/{id}/commands/{command_id}`, with the authenticated requester, then listens to `/devices/{id}/acks/{command_id}`. Keep correlation, lifecycle timeouts, authorization and deduplication independent from reported telemetry. Validate real device behavior and scoped RTDB access with hardware and Firebase Emulator tests.
4. Add an authenticated FastAPI client for `/assistant/interpret`, `/assistant/transcribe` and `/assistant/dispatch` from the draft OpenAPI contract. Dispatch acceptance starts monitoring the ACK. Agree on a read-only status-query API before moving the mock status prompts to a live NLP service. The microphone currently displays an unavailable message and never records.
5. Replace `PeopleRepository` with the authorized FastAPI enrollment and revocation client when consented capture and backend protections are ready. The current role labels are demo display values. Raw images and biometric templates belong only in the approved backend design.
6. Use an approved trusted notification producer for real push delivery, and confirm preferences, heartbeat limits, lighting policy, servo behavior and failure codes with the affected firmware owners.

The demo's local assistant matches a small set of English phrases. No AI inference, actual speech recognition, Bluetooth, hardware control, cloud persistence, Firebase or network access runs in the app.
