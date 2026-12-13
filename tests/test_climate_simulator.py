import unittest
from unittest.mock import patch

from firmware.climate.simulator import ClimateSimulator


class ClimateSimulatorTests(unittest.TestCase):

    def setUp(self):
        self.settings = {
            "version": "1.0",
            "device_id": "climate",
            "auto_enabled": True,
            "temperature_on_c": 30,
            "temperature_off_c": 28
        }

        with patch(
            "firmware.climate.simulator.load_settings",
            return_value=self.settings.copy()
        ):
            self.simulator = ClimateSimulator()

    def move_to_high_temperature(self):
        self.simulator.next_reading()
        self.simulator.next_reading()

    def test_initial_state(self):
        self.assertEqual(
            self.simulator.temperature, 29.2
        )
        self.assertEqual(
            self.simulator.humidity, 54.5
        )
        self.assertFalse(self.simulator.fan_on)
        self.assertTrue(
            self.simulator.settings["auto_enabled"]
        )

    def test_automatic_temperature_cycle(self):
        expected_states = [
            False, False, True, True, True, False
        ]

        actual_states = [self.simulator.fan_on]

        for _ in range(5):
            self.simulator.next_reading()
            actual_states.append(
                self.simulator.fan_on
            )

        self.assertEqual(
            actual_states, expected_states
        )

    def test_manual_turn_on(self):
        self.simulator.set_auto_mode(False)

        ack = self.simulator.execute_command(
            "turn_on"
        )

        self.assertTrue(self.simulator.fan_on)
        self.assertEqual(ack["status"], "completed")
        self.assertIsNone(ack["error_code"])

    def test_manual_turn_off(self):
        self.simulator.set_auto_mode(False)

        self.simulator.execute_command("turn_on")

        ack = self.simulator.execute_command(
            "turn_off"
        )

        self.assertFalse(self.simulator.fan_on)
        self.assertEqual(ack["status"], "completed")

    def test_manual_mode_ignores_temperature(self):
        self.simulator.set_auto_mode(False)

        self.move_to_high_temperature()

        self.assertEqual(
            self.simulator.temperature, 30.2
        )

        self.assertFalse(self.simulator.fan_on)

    def test_enable_automatic_mode(self):
        self.simulator.set_auto_mode(False)

        self.move_to_high_temperature()

        self.assertFalse(self.simulator.fan_on)

        self.simulator.set_auto_mode(True)

        self.assertTrue(self.simulator.fan_on)

    def test_reject_manual_command_in_auto_mode(self):
        self.move_to_high_temperature()

        ack = self.simulator.execute_command(
            "turn_off"
        )

        self.assertEqual(ack["status"], "rejected")

        self.assertEqual(
            ack["error_code"],
            "AUTO_MODE_ENABLED"
        )

        self.assertTrue(self.simulator.fan_on)

    def test_telemetry_matches_fan_state(self):
        self.simulator.set_auto_mode(False)

        self.simulator.execute_command("turn_on")

        telemetry = self.simulator.get_telemetry()

        self.assertEqual(
            telemetry["device_id"], "climate"
        )

        self.assertEqual(
            telemetry["sensors"]["temperature_c"],
            self.simulator.temperature
        )

        self.assertEqual(
            telemetry["sensors"]["humidity_pct"],
            self.simulator.humidity
        )

        self.assertTrue(
            telemetry["reported"]["fan_on"]
        )

        self.simulator.execute_command("turn_off")

        telemetry = self.simulator.get_telemetry()

        self.assertFalse(
            telemetry["reported"]["fan_on"]
        )

    def test_unique_command_ids(self):
        self.simulator.set_auto_mode(False)

        first_ack = self.simulator.execute_command(
            "turn_on"
        )

        second_ack = self.simulator.execute_command(
            "turn_off"
        )

        self.assertNotEqual(
            first_ack["command_id"],
            second_ack["command_id"]
        )


if __name__ == "__main__":
    unittest.main()