# M2 Flutter Foundation — simplified mobile UI (local demo)

## What works
- Demo sign-in / exit demo (no real identity), compact dashboard list, all five sample devices, shared navigation, and light/dark theme.
- Garage starts in **Auto Mode**. The simulator calculates occupancy from the distance and the existing settings fixture's 30 cm threshold. It switches the reported LED on when occupied and off when available.
- **Manual Mode** preserves the current LED state when selected. The sensor still determines occupancy; it no longer changes the LED. The single Parking LED switch sends the existing immutable v1 command and waits for a separate simulated ACK and matching reported state.
- Returning to Auto Mode immediately reconciles the simulated LED with the current occupancy. Manual commands are disabled in Auto Mode and rejected by the mock repository even if a caller bypasses the UI. Mode changes and demo sensor controls are disabled while a manual command is pending in the app; the mock also rejects delayed manual commands if mode changed in the meantime.
- `Car arrives` and `Car leaves` simulate 15.4 cm and 65.0 cm. ACK scenarios (completed, failed, rejected, no ACK) are for manual commands only. Settings changes and automatic sensor reactions are local simulation, not fabricated manual command ACKs.
- Other device behavior and the assistant placeholder are unchanged. Login and dashboard use less visual detail. Garage command feedback is simplified; detailed simulated errors and the sensor/ACK test controls are inside a collapsed Demo tools section.

## Integration boundaries and proposed behavior
The settings model preserves the exact `contracts/examples/settings-garage.json` shape (`version`, `device_id`, `auto_enabled`, `garage_distance_threshold_cm`). The demo assumes `distance_cm <= threshold` means occupied; this comparison, calibration, mode transitions, manual rejection and behavior on sensor faults must be confirmed with the affected owners before real firmware integration. The 30 cm value is a fixture default, not a validated physical calibration.

`DeviceRepository.watchDevices()` and `CommandRepository.submit()` are unchanged. `GarageDemoControls` is a separate local-only interface, injected only for the built-in mock; it must not be used as live settings authorization. The mock emits garage updates through the shared device stream, leaving other device objects untouched. Fixture timestamps are not treated as real heartbeats. Demo state persists during the current process (including exit and re-entry); restarting the app resets it to the fixture, with Auto Mode enabled.

Live mode settings belong at `/devices/garage/settings`, subject to M1's approved access rules. Live firmware must independently enforce the mode, allowed actions, expiry and duplicate handling; confirm sensor calibration/threshold boundary with the team and M6. No changes to shared contracts, Firebase rules, firmware, dependencies, generated platform files, or other members' screens. Shared shell and main only receive the new garage demo interface. This is a cumulative source-only patch over the foundation, phase 2 and garage automation updates. It includes the previously corrected garage lint conditions. No actual Firebase writes, network calls or hardware actuation occur.

## Verify from mobile/ (CMD)

```cmd
dart format lib test
flutter --no-version-check analyze
flutter --no-version-check test
flutter --no-version-check run -d emulator-5554
```

Manual checks:
1. Enter demo: the dashboard lists all five devices. Tap Garage. Auto Mode is on, parking is Occupied, distance is 15.4 cm and Parking LED is On. The LED switch is disabled. Demo tools start collapsed.
2. Expand Demo tools, select Car leaves: Available / 65.0 cm / LED Off. Car arrives: Occupied / 15.4 cm / LED On.
3. Switch Auto Mode off, select Successful ACK in Demo tools, then toggle Parking LED off. The switch keeps the reported state while Sending command... is visible; it changes only after matching successful ACK and reported state. Occupancy remains Occupied.
4. Test Failed ACK, Rejected ACK and No ACK / timeout (10 seconds) in manual mode; the reported LED should not change. Return to Auto Mode: LED follows occupancy again.
5. Close Demo tools. Return to dashboard; garage status reflects the simulated reading. Check dark mode and logout. No real login, Firebase connection or AI inference is included.

Expected Flutter test count: 22 (10 repository + 12 widget tests). Run on your development machine; Flutter/Dart SDK is unavailable in the patch authoring environment. This demo does not replace Firebase Emulator tests or real hardware tests.
