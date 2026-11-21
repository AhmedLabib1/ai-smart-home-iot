# Lighting module — owner M3

ESP32 + LDR + LED. Telemetry `light_raw` (ADC raw, not lux); reported `led_on`. Threshold from RTDB settings and auto/manual mode.

Required: Wi-Fi reconnect, RTDB auth, heartbeat UTC ms, bounded dedupe cache/persistence, expiry checks, command ACK, self-test. Pin map and circuit drawing pending owner sign-off.
