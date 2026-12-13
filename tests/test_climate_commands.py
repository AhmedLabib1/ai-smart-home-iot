import unittest

from unittest.mock import patch

from firmware.climate.command_handler import CommandHandler


class ClimateCommandTests(unittest.TestCase):

    def setUp(self):

        self.handler = CommandHandler()

        self.now = 1795877564590

        self.clock = patch(
            "firmware.climate.command_handler.current_time_ms",
            return_value=self.now
        )

        self.clock.start()
        self.addCleanup(self.clock.stop)

        self.settings = {
            "version": "1.0",
            "device_id": "climate",
            "auto_enabled": False,
            "temperature_on_c": 30,
            "temperature_off_c": 28
        }

    def build_command(
        self,
        action="turn_on",
        command_id="cmd_climate_001"
    ):

        return {
            "version": "1.0",
            "command_id": command_id,
            "device_id": "climate",
            "action": action,
            "source": "manual",
            "requested_by": "demo_user",
            "created_at_ms": self.now,
            "expires_at_ms": self.now + 10_000,
            "status": "pending"
        }

    def test_valid_turn_on(self):

        command = self.build_command("turn_on")

        fan_on, ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertTrue(fan_on)
        self.assertEqual(ack["status"], "completed")
        self.assertIsNone(ack["error_code"])

        self.assertEqual(
            ack["command_id"],
            command["command_id"]
        )

    def test_valid_turn_off(self):

        command = self.build_command("turn_off")

        fan_on, ack = self.handler.process_command(
            command, True, self.settings
        )

        self.assertFalse(fan_on)
        self.assertEqual(ack["status"], "completed")
        self.assertIsNone(ack["error_code"])

    def test_expired_command(self):

        command = self.build_command()

        command["created_at_ms"] = self.now - 20_000
        command["expires_at_ms"] = self.now - 10_000

        fan_on, ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertFalse(fan_on)
        self.assertEqual(ack["status"], "rejected")
        self.assertEqual(
            ack["error_code"],
            "COMMAND_EXPIRED"
        )

    def test_invalid_command_time(self):

        command = self.build_command()

        command["expires_at_ms"] = (
            command["created_at_ms"] - 1
        )

        fan_on, ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertFalse(fan_on)
        self.assertEqual(ack["status"], "rejected")
        self.assertEqual(
            ack["error_code"],
            "INVALID_COMMAND_TIME"
        )

    def test_future_command(self):

        command = self.build_command()

        command["created_at_ms"] = self.now + 5_000
        command["expires_at_ms"] = self.now + 15_000

        fan_on, ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertFalse(fan_on)
        self.assertEqual(ack["status"], "rejected")
        self.assertEqual(
            ack["error_code"],
            "INVALID_COMMAND_TIME"
        )

    def test_invalid_action(self):

        command = self.build_command("unlock")

        fan_on, ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertFalse(fan_on)
        self.assertEqual(ack["status"], "rejected")
        self.assertEqual(
            ack["error_code"],
            "INVALID_COMMAND"
        )

    def test_invalid_source(self):

        command = self.build_command()
        command["source"] = "unknown"

        fan_on, ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertFalse(fan_on)
        self.assertEqual(ack["status"], "rejected")
        self.assertEqual(
            ack["error_code"],
            "INVALID_COMMAND"
        )

    def test_reject_command_in_auto_mode(self):

        self.settings["auto_enabled"] = True

        command = self.build_command()

        fan_on, ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertFalse(fan_on)
        self.assertEqual(ack["status"], "rejected")
        self.assertEqual(
            ack["error_code"],
            "AUTO_MODE_ENABLED"
        )

    def test_duplicate_command(self):

        command = self.build_command("turn_on")

        fan_on, first_ack = self.handler.process_command(
            command, False, self.settings
        )

        self.assertTrue(fan_on)

        off_command = self.build_command(
            "turn_off",
            "cmd_climate_002"
        )

        fan_on, _ = self.handler.process_command(
            off_command, fan_on, self.settings
        )

        self.assertFalse(fan_on)

        fan_on, duplicate_ack = (
            self.handler.process_command(
                command, fan_on, self.settings
            )
        )

        self.assertFalse(fan_on)

        self.assertEqual(
            first_ack,
            duplicate_ack
        )

    def test_conflicting_command_id(self):

        first_command = self.build_command("turn_on")

        self.handler.process_command(
            first_command, False, self.settings
        )

        conflicting_command = self.build_command(
            "turn_off"
        )

        with self.assertRaises(ValueError):

            self.handler.process_command(
                conflicting_command,
                True,
                self.settings
            )

    def test_wrong_device(self):

        command = self.build_command()
        command["device_id"] = "lighting"

        with self.assertRaises(ValueError):

            self.handler.process_command(
                command, False, self.settings
            )

    def test_invalid_command_id(self):

        command = self.build_command()
        command["command_id"] = "123"

        with self.assertRaises(ValueError):

            self.handler.process_command(
                command, False, self.settings
            )


if __name__ == "__main__":
    unittest.main()