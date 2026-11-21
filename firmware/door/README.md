# Door module — owner M1

ESP32 + servo + magnetic reed switch. Telemetry `door_closed`, reported `lock_position`. Do NOT equate servo setpoint to physical closed door.

Required: Wi-Fi reconnect, RTDB auth, heartbeat UTC ms, bounded dedupe cache/persistence, expiry checks, command ACK, self-test. Pin map and circuit drawing pending owner sign-off.
