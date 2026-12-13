# Atrium Door Auto-Lock | Firmware Phase 6.1

## Scope

- Same NodeMCU-32S ESP32 and GPIO17 servo; Lighting, Garage, Climate, Door and Security keep their existing behavior.
- `devices/door/settings/auto_enabled=true` enables the Door auto-lock timer. `auto_lock_seconds=15` sets its delay (valid range 5–300 seconds).
- The Flutter Door screen now offers Automatic/Manual mode and the delay control. **Manual Lock and Unlock commands work in either mode.**
- In Automatic mode, after the servo's **Unlock** movement is estimated complete (1 second after the command), start the local timer. If it remains Unlocked for 15 seconds, command servo **Lock** (90 degrees). Changing mode or delay while already unlocked starts a fresh timer. Repeated settings refreshes with unchanged values do not reset it.
- Manual Lock cancels the pending timer. Manual mode cancels it and leaves the servo at its last commanded position. An unlock with auto-lock disabled does not start any timer.
- The timeout uses `millis()` in the Arduino main loop, so it keeps working if Flutter is closed or Firebase/Wi-Fi disconnects **after the enabled setting has reached the ESP32**.
- The servo doesn't report its physical angle. `Closed / Opened` in the app represent the last **estimated commanded lock position**. No reed switch is present; do not use this as a certified security lock.
- On reboot the lock position is `unknown` until a command completes, and auto-lock defaults to disabled until valid cloud settings are received. During a sustained cloud outage after reboot, auto-lock cannot be configured from Firebase.

## Safe rollout

1. Apply the patch on top of Phase 6. The current firmware version changes to `atrium-hub-phase6.1`.
2. Run `flutter analyze`, `flutter test`; run Firebase emulator test suite. **No database rules deploy or new device custom claims are needed**: the existing rules already allow approved users to change `auto_enabled` and set integer `auto_lock_seconds` from 5 to 300.
3. In Arduino IDE run Verify first and inspect Flash size (Phase 6 used 95% of the default app partition). If the program doesn't fit, stop and review flash/partitions before Upload.
4. Upload the sketch, then open Serial Monitor (115200, New Line). Run `status door` and `cloud` to verify `auto_lock_enabled` and `door_telemetry_ok`.
5. Build and install the new Flutter APK using the existing Firebase config. On Door page choose **Automatic**, set delay to **15 sec**, and confirm these Firebase settings. Allow a settings refresh cycle (~8 s, subject to network delay) and check `status door` reports `auto_lock_enabled=true`.
6. In Flutter press Unlock: servo reaches 0 degrees, wait for it to finish, then after ~15 seconds servo should return to 90 degrees. Test that a manual Lock cancels the countdown and switching to Manual stops automatic locking.
7. Confirm other modules remain online; Door `reported.lock_position` updates after the servo movement. Avoid obstructing the servo mechanism. Power servos from an adequate supply with common GND, not directly from a GPIO.

## Debugging

- `auto_lock_enabled=false` after app toggle: verify the mobile has updated `devices/door/settings` and wait for Firmware settings refresh; `status door` shows locally applied settings.
- `auto_lock_countdown_active=false` when locked or moving is normal. After Unlock completes in Automatic mode it should become true.
- No need to send an `auto_lock` command: it is internal to the ESP32 and won't create a cloud command ACK. The Door telemetry should change to `locked` on the next scheduled heartbeat.
