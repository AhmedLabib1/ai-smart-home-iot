# Device capabilities — v0.2 proposed contract

| ID | Real sensor fields (`telemetry.sensors`) | Reported fields | Supported commands (`action`) | Settings / ownership |
|---|---|---|---|---|
| `door` | `door_closed: boolean` | `lock_position: "locked" or "unlocked"` (estimated) | `lock`, `unlock` | `auto_lock_seconds` 5–300; M1 |
| `garage` | `distance_cm: number`, `occupied: boolean` | `indicator_on: boolean` | `turn_on`, `turn_off` (indicator ONLY) | `garage_distance_threshold_cm`; M2 |
| `lighting` | `light_raw`, `outdoor_light_raw` (ADC integer, **not lux**) | `led_on` (Living), `outdoor_led_on` | `turn_on`, `turn_off` (Living); `turn_on_outdoor`, `turn_off_outdoor` (Outdoor) | `auto_enabled`, `light_threshold_raw` (Living); `outdoor_auto_enabled`, `outdoor_light_threshold_raw` (Outdoor); M3 |
| `climate` | `temperature_c: number`, `humidity_pct: number` | `fan_on: boolean` | `turn_on`, `turn_off` | `temperature_on_c` and `temperature_off_c`; M4 |
| `security` | `motion_detected: boolean`, `sensor_ready: boolean` | `armed: boolean`, `alarm_on: boolean` | `arm`, `disarm`, `silence_alarm` | Manual arming after PIR warm-up; 5-second buzzer; M5 |

Living commands `turn_on/turn_off` keep their original meaning; Outdoor uses separate actions with no parameters. Both zones require Manual mode for app toggles. The three other LEDs remain local-only.

Manual `turn_on/turn_off` controls **the selected actuator only**, not an undefined device. No generic `execute` commands, remote GPIO pin selection, or shell commands. Settings have dedicated paths; scheduling operates on lighting settings, not new unreviewed actions.

## Policy to freeze
- Door unlock is treated as sensitive even for a model door. Direct app command permitted to authorized admin only; face-derived unlock sent only by backend after liveness and authorization, with an expiry.
- AI `clarify/unsupported` never dispatches a device command. Disarming security is sensitive and needs explicit confirmation/authorization.
- Member 1 owns trusted server policy; member 2 owns assistant action mapping; device owners must independently validate action, expiry and hardware conditions.
- On door-open signal, do not auto-lock until door sensor reports closed; a servo command is not proof of physical closure.
