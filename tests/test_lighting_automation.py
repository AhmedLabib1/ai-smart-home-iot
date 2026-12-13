"""Unit tests for Smart Lighting automation and scheduling (Member 3)."""

import copy
import json
import unittest
from datetime import datetime
from pathlib import Path
from zoneinfo import ZoneInfo

from jsonschema import Draft202012Validator

from firmware.lighting.automation import (
    LightingController,
    SettingsError,
    in_schedule_window,
    local_minutes_of_day,
    threshold_wants_on,
    validate_settings,
)

ROOT = Path(__file__).resolve().parents[1]
CONTRACTS = ROOT / "contracts"
SETTINGS = json.loads((CONTRACTS / "examples" / "settings-lighting.json").read_text(encoding="utf-8"))
SETTINGS_SCHEMA = Draft202012Validator(
    json.loads((CONTRACTS / "schemas" / "device-settings.v1.schema.json").read_text(encoding="utf-8"))
)
CAIRO = ZoneInfo("Africa/Cairo")


def cairo_ms(text):
    return int(datetime.strptime(text, "%Y-%m-%d %H:%M").replace(tzinfo=CAIRO).timestamp() * 1000)


def utc_ms(text):
    return int(datetime.strptime(text + "+0000", "%Y-%m-%d %H:%M%z").timestamp() * 1000)


def settings(**overrides):
    s = copy.deepcopy(SETTINGS)
    schedule = overrides.pop("schedule", None)
    s.update(overrides)
    if schedule:
        s["schedule"].update(schedule)
    return s


class ThresholdTests(unittest.TestCase):
    def test_dark_turns_on(self):
        self.assertTrue(threshold_wants_on(399, 400, False))

    def test_at_threshold_is_not_dark(self):
        self.assertFalse(threshold_wants_on(400, 400, False))

    def test_bright_turns_off(self):
        self.assertFalse(threshold_wants_on(450, 400, True, hysteresis=50))

    def test_deadband_holds_previous_state(self):
        self.assertTrue(threshold_wants_on(420, 400, True, hysteresis=50))
        self.assertFalse(threshold_wants_on(420, 400, False, hysteresis=50))

    def test_rejects_invalid_reading(self):
        for bad in (-1, 4096, 12.5, "400", True, None):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                threshold_wants_on(bad, 400, False)


class SettingsValidationTests(unittest.TestCase):
    def test_example_settings_valid(self):
        validate_settings(SETTINGS)

    def test_rejects_out_of_range_threshold(self):
        for bad in (-1, 4096, 400.5, "400", True):
            with self.subTest(bad=bad), self.assertRaises(SettingsError):
                validate_settings(settings(light_threshold_raw=bad))

    def test_rejects_wrong_device_and_cross_device_field(self):
        with self.assertRaises(SettingsError):
            validate_settings(settings(device_id="climate"))
        with self.assertRaises(SettingsError):
            validate_settings(settings(temperature_on_c=30))

    def test_rejects_bad_schedule(self):
        bad_schedules = [
            {"on_time_local": "7:00"},
            {"off_time_local": "24:00"},
            {"timezone": "UTC"},
            {"enabled": "yes"},
            {"on_time_local": "19:00", "off_time_local": "19:00"},
        ]
        for patch in bad_schedules:
            with self.subTest(patch=patch), self.assertRaises(SettingsError):
                validate_settings(settings(schedule=patch))

    def test_python_validation_agrees_with_json_schema(self):
        """Anything the schema rejects, validate_settings must also reject."""
        candidates = [
            SETTINGS,
            settings(light_threshold_raw=5000),
            settings(device_id="garage"),
            settings(schedule={"timezone": "Europe/London"}),
            settings(extra_key=1),
        ]
        for c in candidates:
            schema_ok = SETTINGS_SCHEMA.is_valid(c)
            try:
                validate_settings(c)
                python_ok = True
            except SettingsError:
                python_ok = False
            with self.subTest(candidate=c):
                if not schema_ok:
                    self.assertFalse(python_ok)


class ScheduleTests(unittest.TestCase):
    def test_simple_window(self):
        self.assertFalse(in_schedule_window(18 * 60 + 59, "19:00", "23:00"))
        self.assertTrue(in_schedule_window(19 * 60, "19:00", "23:00"))
        self.assertTrue(in_schedule_window(22 * 60 + 59, "19:00", "23:00"))
        self.assertFalse(in_schedule_window(23 * 60, "19:00", "23:00"))

    def test_window_crossing_midnight(self):
        self.assertTrue(in_schedule_window(23 * 60, "22:00", "06:00"))
        self.assertTrue(in_schedule_window(0, "22:00", "06:00"))
        self.assertTrue(in_schedule_window(5 * 60 + 59, "22:00", "06:00"))
        self.assertFalse(in_schedule_window(6 * 60, "22:00", "06:00"))
        self.assertFalse(in_schedule_window(12 * 60, "22:00", "06:00"))

    def test_cairo_winter_is_utc_plus_2(self):
        self.assertEqual(local_minutes_of_day(utc_ms("2026-01-15 17:00")), 19 * 60)

    def test_cairo_summer_dst_is_utc_plus_3(self):
        self.assertEqual(local_minutes_of_day(utc_ms("2026-07-01 16:00")), 19 * 60)


class ControllerTests(unittest.TestCase):
    def setUp(self):
        self.c = LightingController(hysteresis=50)
        self.now = cairo_ms("2026-11-29 12:00")

    def test_no_automation_before_settings(self):
        self.assertEqual(self.c.mode(), "manual")
        self.assertEqual(self.c.step(100, self.now), (False, None))

    def test_auto_mode_follows_threshold(self):
        self.c.update_settings(settings(auto_enabled=True, light_threshold_raw=400))
        self.assertEqual(self.c.step(300, self.now), (True, "auto"))
        self.assertEqual(self.c.step(460, self.now), (False, "auto"))

    def test_manual_mode_never_auto_switches(self):
        self.c.update_settings(settings(auto_enabled=False))
        self.c.apply_manual("turn_on")
        self.assertEqual(self.c.step(4000, self.now), (True, None))
        self.c.apply_manual("turn_off")
        self.assertEqual(self.c.step(0, self.now), (False, None))

    def test_manual_override_holds_until_next_edge(self):
        self.c.update_settings(settings(auto_enabled=True, light_threshold_raw=400))
        self.c.step(300, self.now)                 # dark -> on
        self.c.apply_manual("turn_off")            # user turns it off
        self.assertEqual(self.c.step(250, self.now), (False, None))  # still dark: holds
        self.c.step(900, self.now)                 # bright edge
        self.assertEqual(self.c.step(200, self.now), (True, "auto"))  # new dark edge

    def test_invalid_settings_keep_previous(self):
        self.c.update_settings(settings(light_threshold_raw=400))
        error = self.c.update_settings(settings(light_threshold_raw=9999))
        self.assertIsNotNone(error)
        self.assertEqual(self.c.settings["light_threshold_raw"], 400)

    def test_threshold_change_applies_immediately(self):
        self.c.update_settings(settings(light_threshold_raw=400))
        self.assertEqual(self.c.step(500, self.now), (False, None))
        self.c.update_settings(settings(light_threshold_raw=600))
        self.assertEqual(self.c.step(500, self.now), (True, "auto"))

    def test_schedule_overrides_auto(self):
        self.c.update_settings(settings(auto_enabled=True, schedule={"enabled": True}))
        # 19:30 Cairo, very bright room: schedule still says ON
        self.assertEqual(self.c.step(4000, cairo_ms("2026-11-29 19:30")), (True, "schedule"))
        # 23:00: schedule turns it OFF even though the room is dark
        self.assertEqual(self.c.step(0, cairo_ms("2026-11-29 23:00")), (False, "schedule"))

    def test_schedule_paused_when_clock_not_synced(self):
        self.c.update_settings(settings(schedule={"enabled": True}))
        self.assertEqual(self.c.step(100, 5_000), (False, None))  # ESP32 at 1970

    def test_unsupported_manual_action(self):
        with self.assertRaises(ValueError):
            self.c.apply_manual("unlock")


if __name__ == "__main__":
    unittest.main()
