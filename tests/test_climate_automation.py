import json
import unittest
from pathlib import Path

from firmware.climate.automation import (
    calculate_fan_state,
    validate_thresholds
)


PROJECT_ROOT = Path(__file__).resolve().parents[1]

SETTINGS_PATH = (
    PROJECT_ROOT
    / "contracts"
    / "examples"
    / "settings-climate.json"
)


class ClimateAutomationTests(unittest.TestCase):

    def setUp(self):
        self.settings = json.loads(
            SETTINGS_PATH.read_text(encoding="utf-8")
        )

        self.settings.update({
            "auto_enabled": True,
            "temperature_on_c": 30,
            "temperature_off_c": 28
        })

    def test_fan_on_above_threshold(self):
        result = calculate_fan_state(
            31, False, self.settings
        )
        self.assertTrue(result)

    def test_fan_on_at_threshold(self):
        result = calculate_fan_state(
            30, False, self.settings
        )
        self.assertTrue(result)

    def test_fan_off_below_threshold(self):
        result = calculate_fan_state(
            27, True, self.settings
        )
        self.assertFalse(result)

    def test_fan_off_at_threshold(self):
        result = calculate_fan_state(
            28, True, self.settings
        )
        self.assertFalse(result)

    def test_keep_fan_on_between_thresholds(self):
        result = calculate_fan_state(
            29, True, self.settings
        )
        self.assertTrue(result)

    def test_keep_fan_off_between_thresholds(self):
        result = calculate_fan_state(
            29, False, self.settings
        )
        self.assertFalse(result)

    def test_manual_mode_keeps_fan_off(self):
        self.settings["auto_enabled"] = False

        result = calculate_fan_state(
            35, False, self.settings
        )
        self.assertFalse(result)

    def test_manual_mode_keeps_fan_on(self):
        self.settings["auto_enabled"] = False

        result = calculate_fan_state(
            20, True, self.settings
        )
        self.assertTrue(result)

    def test_reject_equal_thresholds(self):
        self.settings["temperature_off_c"] = 30

        with self.assertRaises(ValueError):
            validate_thresholds(self.settings)

    def test_reject_reversed_thresholds(self):
        self.settings["temperature_off_c"] = 32

        with self.assertRaises(ValueError):
            validate_thresholds(self.settings)

    def test_complete_temperature_cycle(self):
        temperatures = [
            29.2, 29.6, 30.2, 31.5, 29, 27.8
        ]

        expected_states = [
            False, False, True, True, True, False
        ]

        fan_on = False
        actual_states = []

        for temperature in temperatures:
            fan_on = calculate_fan_state(
                temperature,
                fan_on,
                self.settings
            )

            actual_states.append(fan_on)

        self.assertEqual(
            actual_states,
            expected_states
        )


if __name__ == "__main__":
    unittest.main()