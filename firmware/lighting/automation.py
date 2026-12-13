"""Smart Lighting automation logic (Member 3 - Smart Lighting).

Pure decision logic shared by the Python simulator and used as the
reference behaviour for the ESP32 firmware. It has no Firebase or GPIO
code so it can be unit tested without hardware.

Contract: contracts/schemas/device-settings.v1.schema.json (lighting)
Design notes: docs/lighting-scheduling.md

Rules implemented here
----------------------
1. Settings come from /devices/lighting/settings. Invalid settings are
   rejected and the last valid settings stay active (never act on bad data).
2. Mode priority:  schedule (if enabled)  >  auto threshold (if enabled)
   > manual only.
3. Automation is EDGE-TRIGGERED: it only changes the LED when its own
   desired state changes (threshold crossed, schedule boundary reached,
   or settings changed). A manual command therefore "sticks" until the
   next automation edge instead of being overwritten on the next loop.
4. LDR wiring assumption: a LOWER light_raw means DARKER. The LED turns
   on when light_raw < light_threshold_raw.
"""

import re
from datetime import datetime, timezone
from zoneinfo import ZoneInfo

DEVICE_ID = "lighting"
CONTRACT_VERSION = "1.0"
SCHEDULE_TIMEZONE = "Africa/Cairo"

LIGHT_RAW_MIN = 0
LIGHT_RAW_MAX = 4095  # ESP32 12-bit ADC

# Noise deadband around the threshold so the LED does not flicker when the
# reading hovers near it. This is signal filtering, not a business threshold
# (the threshold itself always comes from Firebase settings).
DEFAULT_HYSTERESIS_RAW = 50

# Timestamps earlier than this mean the clock was never NTP-synced
# (an ESP32 boots at 1970). Schedules are paused until the clock is valid.
MIN_VALID_EPOCH_MS = 1_704_067_200_000  # 2024-01-01T00:00:00Z

_HHMM = re.compile(r"^([01][0-9]|2[0-3]):[0-5][0-9]$")
_ALLOWED_KEYS = {"version", "device_id", "auto_enabled", "light_threshold_raw", "schedule",
                 "outdoor_auto_enabled", "outdoor_light_threshold_raw"}
_SCHEDULE_KEYS = {"enabled", "on_time_local", "off_time_local", "timezone"}


class SettingsError(ValueError):
    """Raised when lighting settings break the contract."""


# --------------------------------------------------------------------------
# Settings validation
# --------------------------------------------------------------------------

def _is_int(value):
    # bool is a subclass of int in Python; the contract wants a real integer.
    return isinstance(value, int) and not isinstance(value, bool)


def validate_settings(settings):
    """Check lighting settings against the v1 contract plus logical rules.

    Mirrors device-settings.v1 for the lighting device so the same checks
    can be ported to C++ on the ESP32, and adds one rule the schema cannot
    express: a schedule's on and off times must differ.
    """
    if not isinstance(settings, dict):
        raise SettingsError("settings must be an object")

    unknown = set(settings) - _ALLOWED_KEYS
    if unknown:
        raise SettingsError(f"unknown settings keys: {sorted(unknown)}")

    if settings.get("version") != CONTRACT_VERSION:
        raise SettingsError("version must be '1.0'")
    if settings.get("device_id") != DEVICE_ID:
        raise SettingsError("device_id must be 'lighting'")
    if not isinstance(settings.get("auto_enabled"), bool):
        raise SettingsError("auto_enabled must be a boolean")

    threshold = settings.get("light_threshold_raw")
    if not _is_int(threshold) or not LIGHT_RAW_MIN <= threshold <= LIGHT_RAW_MAX:
        raise SettingsError("light_threshold_raw must be an integer 0-4095")

    if "outdoor_auto_enabled" in settings and not isinstance(settings["outdoor_auto_enabled"], bool):
        raise SettingsError("outdoor_auto_enabled must be a boolean")
    if "outdoor_light_threshold_raw" in settings:
        outdoor_threshold = settings["outdoor_light_threshold_raw"]
        if not _is_int(outdoor_threshold) or not LIGHT_RAW_MIN <= outdoor_threshold <= LIGHT_RAW_MAX:
            raise SettingsError("outdoor_light_threshold_raw must be an integer 0-4095")

    if "schedule" in settings:
        validate_schedule(settings["schedule"])


def validate_schedule(schedule):
    if not isinstance(schedule, dict):
        raise SettingsError("schedule must be an object")
    if set(schedule) != _SCHEDULE_KEYS:
        raise SettingsError(f"schedule must have exactly {sorted(_SCHEDULE_KEYS)}")
    if not isinstance(schedule["enabled"], bool):
        raise SettingsError("schedule.enabled must be a boolean")
    for key in ("on_time_local", "off_time_local"):
        value = schedule[key]
        if not isinstance(value, str) or not _HHMM.match(value):
            raise SettingsError(f"schedule.{key} must be HH:MM (24h)")
    if schedule["timezone"] != SCHEDULE_TIMEZONE:
        raise SettingsError("schedule.timezone must be 'Africa/Cairo'")
    if schedule["on_time_local"] == schedule["off_time_local"]:
        raise SettingsError("schedule on and off times must differ")


# --------------------------------------------------------------------------
# Threshold rule
# --------------------------------------------------------------------------

def threshold_wants_on(light_raw, threshold, previous_desired, hysteresis=DEFAULT_HYSTERESIS_RAW):
    """Return True if the room is dark enough for the LED to be on.

    - light_raw <  threshold               -> on
    - light_raw >= threshold + hysteresis  -> off
    - in between                           -> keep previous decision
    """
    if not _is_int(light_raw) or not LIGHT_RAW_MIN <= light_raw <= LIGHT_RAW_MAX:
        raise ValueError("light_raw must be an integer 0-4095")

    if light_raw < threshold:
        return True
    if light_raw >= threshold + hysteresis:
        return False
    # Inside the deadband: hold. With no history, treat as "not dark".
    return bool(previous_desired)


# --------------------------------------------------------------------------
# Schedule rule
# --------------------------------------------------------------------------

def hhmm_to_minutes(value):
    hours, minutes = value.split(":")
    return int(hours) * 60 + int(minutes)


def local_minutes_of_day(now_ms, tz_name=SCHEDULE_TIMEZONE):
    """Convert a UTC epoch-ms timestamp to minutes since local midnight.

    Uses the IANA tz database, so Egypt's daylight saving time
    (UTC+3 in summer, UTC+2 in winter) is applied automatically.
    """
    local = datetime.fromtimestamp(now_ms / 1000, tz=timezone.utc).astimezone(ZoneInfo(tz_name))
    return local.hour * 60 + local.minute


def in_schedule_window(minute_of_day, on_time_local, off_time_local):
    """True if the LED should be on at this local minute.

    The window is [on, off). It may cross midnight, e.g. 19:00 -> 02:00.
    """
    on_m = hhmm_to_minutes(on_time_local)
    off_m = hhmm_to_minutes(off_time_local)
    if on_m < off_m:
        return on_m <= minute_of_day < off_m
    # Crosses midnight
    return minute_of_day >= on_m or minute_of_day < off_m


def clock_is_valid(now_ms):
    return _is_int(now_ms) and now_ms >= MIN_VALID_EPOCH_MS


# --------------------------------------------------------------------------
# Controller: combines modes with edge-triggered precedence
# --------------------------------------------------------------------------

class LightingController:
    """Holds LED state and decides when automation may change it."""

    def __init__(self, hysteresis=DEFAULT_HYSTERESIS_RAW):
        self.hysteresis = hysteresis
        self.led_on = False          # safe default at boot
        self.settings = None         # no automation until valid settings arrive
        self._last_auto = None       # last threshold decision (for edges)
        self._last_schedule = None   # last schedule decision (for edges)

    # ---- settings -------------------------------------------------------
    def update_settings(self, new_settings):
        """Apply new settings. Returns None on success or an error string.

        On error the previous valid settings stay active.
        """
        try:
            validate_settings(new_settings)
        except SettingsError as exc:
            return str(exc)

        self.settings = dict(new_settings)
        # Forget previous edges so the new configuration applies right away.
        self._last_auto = None
        self._last_schedule = None
        return None

    # ---- mode helpers ---------------------------------------------------
    def schedule_active(self):
        return bool(self.settings and self.settings.get("schedule", {}).get("enabled"))

    def auto_active(self):
        return bool(self.settings and self.settings["auto_enabled"])

    def mode(self):
        if self.schedule_active():
            return "schedule"
        if self.auto_active():
            return "auto"
        return "manual"

    # ---- manual command -------------------------------------------------
    def apply_manual(self, action):
        """Execute a validated manual/assistant command. Returns new state."""
        if action == "turn_on":
            self.led_on = True
        elif action == "turn_off":
            self.led_on = False
        else:
            raise ValueError(f"unsupported action: {action}")
        return self.led_on

    # ---- periodic evaluation -------------------------------------------
    def step(self, light_raw, now_ms):
        """Run one automation tick.

        Returns (led_on, changed_by) where changed_by is 'schedule', 'auto'
        or None when automation did not change the LED this tick.
        """
        mode = self.mode()

        if mode == "schedule":
            if not clock_is_valid(now_ms):
                return self.led_on, None  # unsynced clock: pause schedule
            sched = self.settings["schedule"]
            desired = in_schedule_window(
                local_minutes_of_day(now_ms, sched["timezone"]),
                sched["on_time_local"],
                sched["off_time_local"],
            )
            if desired != self._last_schedule:
                self._last_schedule = desired
                return self._set(desired, "schedule")
            return self.led_on, None

        if mode == "auto":
            desired = threshold_wants_on(
                light_raw,
                self.settings["light_threshold_raw"],
                self._last_auto if self._last_auto is not None else self.led_on,
                self.hysteresis,
            )
            if desired != self._last_auto:
                self._last_auto = desired
                return self._set(desired, "auto")
            return self.led_on, None

        return self.led_on, None  # manual mode: automation never acts

    def _set(self, desired, source):
        changed = desired != self.led_on
        self.led_on = desired
        return self.led_on, (source if changed else None)
