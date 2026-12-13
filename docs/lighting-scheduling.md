# Smart Lighting — automation & scheduling design (M3)

Status: **PROPOSED** — needs review by M6 (scheduling acceptance) and M1/M2 (contract owners) before it is marked FROZEN in `03-decisions-to-freeze.md` (D10, D11).

Reference implementation: `firmware/lighting/automation.py`, `firmware/lighting/command_handler.py`.
Tests: `tests/test_lighting_automation.py`, `tests/test_lighting_commands.py`.
Demo without hardware: `python firmware/lighting/simulator.py`.

## 1. Schedule write format (the only format)

The app writes the whole lighting settings object to `/devices/lighting/settings`. It must validate against `device-settings.v1`. No new fields and no new actions.

```json
{
  "version": "1.0",
  "device_id": "lighting",
  "auto_enabled": true,
  "light_threshold_raw": 400,
  "schedule": {
    "enabled": true,
    "on_time_local": "19:00",
    "off_time_local": "23:00",
    "timezone": "Africa/Cairo"
  }
}
```

| Field | Type / range | Notes |
|---|---|---|
| `auto_enabled` | boolean | LDR threshold automation on/off |
| `light_threshold_raw` | integer 0–4095 | ESP32 ADC raw, **not lux**. LED on when `light_raw < threshold` |
| `schedule.enabled` | boolean | Schedule on/off |
| `schedule.on_time_local` / `off_time_local` | `"HH:MM"` 24h | Local Cairo time. Window is `[on, off)`; may cross midnight (`22:00`→`06:00`) |
| `schedule.timezone` | const `"Africa/Cairo"` | Fixed by schema |

Extra rule (not expressible in the schema, enforced by firmware): `on_time_local != off_time_local`. The app should block it too.

Settings writes are **admin-only** per `firebase/database.rules.json`.

## 2. Execution authority

**On-device scheduler** (D11). The ESP32 evaluates the schedule window itself from its settings and NTP clock.

Why not a cloud/app scheduler writing commands:
- `device-command.v1` has no `source: "schedule"`, so that would need a contract version bump.
- The schedule would stop working whenever the phone or laptop is off.
- The device-action matrix says scheduling operates on lighting **settings**, not new actions.

A scheduled change goes through the same `LightingController` actuation path as manual and auto changes. It is reported in telemetry as `reported.led_on`.

## 3. Mode priority & manual override

```
schedule.enabled  ->  schedule decides
else auto_enabled ->  threshold decides
else              ->  manual only
```

Automation is **edge-triggered**. It changes the LED only when its own decision changes. That happens when a threshold is crossed, a schedule boundary is reached, or settings are updated.

A manual (or assistant) `turn_on` / `turn_off` command therefore always executes and **holds until the next automation edge**. Example: auto turns the LED on at dusk, then the user turns it off. It stays off until the room gets bright and then dark again.

A 50-raw hysteresis deadband (`light_raw >= threshold + 50` → off) stops flicker around the threshold. This is noise filtering, not a business threshold.

## 4. Time zone, DST and clock

- All stored timestamps are UTC epoch **ms** (contract rule).
- Egypt observes DST: UTC+3 from the last Friday of April 00:00 to the last Thursday of October 24:00, UTC+2 otherwise.
  - Python uses the IANA database (`zoneinfo`; on Windows install `tzdata`, which is in `tests/requirements.txt`).
  - ESP32 firmware must use the POSIX TZ string **`EET-2EEST,M4.5.5/0,M10.5.4/24`** with `configTzTime(...)`. Do not use a fixed `+2` offset.
- **Unsynced clock:** before NTP sync the ESP32 clock reads 1970. Any time before 2024-01-01 counts as invalid. While the clock is invalid the **schedule is paused** (no action) and the LED keeps its current state. Telemetry still publishes.
- Drift: re-sync NTP periodically (the ESP32 SNTP default of 1 h is fine). A drift of a few seconds is acceptable for a minute-resolution schedule.

## 5. Offline & failure behaviour

| Situation | Behaviour |
|---|---|
| Wi-Fi/RTDB lost | Keep last valid settings; threshold automation and the schedule keep running locally (schedule needs the clock already synced). No commands are received. |
| Reconnect | Re-read settings; commands older than `expires_at_ms` are rejected with `EXPIRED`, so nothing stale replays. |
| Boot with no settings yet | No automation; LED off (safe default) until valid settings arrive. |
| Invalid settings written | Rejected; previous valid settings stay active. The error is logged on serial. |
| Duplicate command ID | Ignored. No second ACK, because ACKs are write-once. |

## 6. Command ACK error codes (lighting)

`INVALID_COMMAND`, `WRONG_DEVICE`, `UNSUPPORTED_ACTION`, `UNSUPPORTED_SOURCE`, `EXPIRED`, `CREATED_IN_FUTURE` → `status: "rejected"`.
`ACTUATOR_FAILURE` → `status: "failed"`.
A command with an unusable `command_id` cannot be ACKed and is only logged.

## 7. Open questions for the team

1. M6: is the edge-triggered manual-override behaviour acceptable for the scheduling acceptance test?
2. M1/M2: should the error codes above be added to the contracts as an enum?
3. Should the hysteresis width become a settings field? That would need a schema change, so it stays a firmware constant for now.
