# Security module — owner M5

ESP32 + PIR motion sensor + buzzer. Telemetry `motion_detected`; reported `armed`, `alarm_on`. On armed motion trigger event; support mute with warning shown.

Required: Wi-Fi reconnect, RTDB auth, heartbeat UTC ms, bounded dedupe cache/persistence, expiry checks, command ACK, self-test. Pin map and circuit drawing pending owner sign-off.
