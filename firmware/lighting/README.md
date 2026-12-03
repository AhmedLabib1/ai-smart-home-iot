# Lighting module — owner M3

ESP32 + LDR + LED. Telemetry `light_raw` (ADC raw, not lux); reported `led_on`. Threshold from RTDB settings and auto/manual mode.

Required: Wi-Fi reconnect, RTDB auth, heartbeat UTC ms, bounded dedupe cache/persistence, expiry checks, command ACK, self-test. Pin map and circuit drawing pending owner sign-off.

## Software reference (no hardware needed)

| File | Purpose |
|---|---|
| `automation.py` | Settings validation, LDR threshold with hysteresis, Africa/Cairo schedule window (DST-aware), edge-triggered mode priority |
| `command_handler.py` | Command validation (allowlist, expiry, dedupe) and schema-valid ACK building |
| `simulator.py` | Scripted demo of auto, manual override, negative commands, bad settings, schedule |

Design and schedule write format: [`docs/lighting-scheduling.md`](../../docs/lighting-scheduling.md).

```bash
# from the repository root
python -m pip install -r tests/requirements.txt
python firmware/lighting/simulator.py
python -m unittest discover -s tests -v
```

The ESP32 firmware should port the same rules to C++; the Python tests then serve as its behaviour spec.
