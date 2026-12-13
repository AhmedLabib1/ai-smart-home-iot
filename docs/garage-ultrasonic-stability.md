# Garage ultrasonic stability / Phase 4.1

The single ESP32 continues to run Lighting + Garage + Climate. The garage ultrasonic
sensor returns **no valid distance** when a pulse has no echo or returns an out-of-range
measurement. This is distinct from **AVAILABLE**.

## Changes
- Garage auto indicator changes only after **three consecutive qualifying 500-ms readings**; a 3-cm hysteresis band prevents threshold chatter.
- Up to two missed echoes are tolerated. After three consecutive misses, `sensor_ok` becomes `false` and the last confirmed automatic indicator state is **held**, not toggled or interpreted as empty.
- Garage emits a heartbeat even when distance is unavailable. Invalid sensor payloads contain `sensors.sensor_ok=false`, **no** `distance_cm` or `occupied`, and the actual `reported.indicator_on`.
- Flutter distinguishes an online device from a failed sensor. `sensor_ok=false` renders **Sensor unavailable / occupancy unknown**, not **Available**.
- Legacy healthy telemetry without `sensor_ok` is supported in the Flutter decoder; fresh Phase 4.1 telemetry includes `sensor_ok=true` when a reading is valid.

## Demo test
1. Keep a stable flat background around 30-100 cm away so removal of a near object leaves a valid echo. Use the same ground reference and a **5V-to-3.3V level shifter / voltage divider on ECHO** (never direct 5V on ESP32 GPIO 19).
2. Hold a flat board at **10-12 cm** (below the 15-cm threshold) for at least 2 seconds; LED should turn on.
3. Remove the board while leaving the background visible at **more than 18 cm**; after stable valid readings the LED should turn off.
4. Point the sensor into empty space with no echo: the garage remains **Online** (if cloud heartbeats reach Firebase), but UI must show **Sensor unavailable** and keep the last confirmed indicator state (not repeatedly flash it).
5. Watch `/devices/garage/telemetry`: `last_seen_ms` advances, and `sensor_ok` reports status. Confirm Lighting and Climate still update.

`garage_telemetry_ok=true` means **Firebase publish succeeded**, not that the ultrasonic sensor is healthy. Read `sensor_ok` separately. If no echo is frequent even with a flat background, measure ESP32 power/ground integrity, inspect ECHO voltage, and try a separate HC-SR04 test. This firmware cannot repair an electrically unstable or damaged sensor.

**Deploy order:** after local Firebase Emulator tests, deploy the adjusted RTDB rules, upload Phase 4.1 ESP32 firmware, then build/install a new Cloud Flutter APK to display the sensor status. No new device claims are required.
