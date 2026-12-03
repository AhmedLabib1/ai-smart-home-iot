"""Unit tests for Smart Lighting command handling and ACKs (Member 3)."""

import copy
import json
import unittest
from pathlib import Path

from jsonschema import Draft202012Validator

from firmware.lighting.command_handler import (
    EXECUTE,
    IGNORE,
    REJECT,
    CommandProcessor,
    build_ack,
)

ROOT = Path(__file__).resolve().parents[1]
CONTRACTS = ROOT / "contracts"
COMMAND = json.loads((CONTRACTS / "examples" / "command-light-on.json").read_text(encoding="utf-8"))
ACK_SCHEMA = Draft202012Validator(
    json.loads((CONTRACTS / "schemas" / "device-ack.v1.schema.json").read_text(encoding="utf-8"))
)
NOW = COMMAND["created_at_ms"] + 1_000  # 1 s after creation, before expiry


def command(**overrides):
    c = copy.deepcopy(COMMAND)
    c.update(overrides)
    return c


class CommandProcessorTests(unittest.TestCase):
    def setUp(self):
        self.p = CommandProcessor(dedupe_capacity=4)

    def assert_rejected(self, cmd, code, now=NOW):
        decision, ack, reason = self.p.evaluate(cmd, now)
        self.assertEqual(decision, REJECT)
        self.assertEqual(reason, code)
        self.assertEqual(ack["status"], "rejected")
        self.assertEqual(ack["error_code"], code)
        ACK_SCHEMA.validate(ack)

    def test_valid_command_executes(self):
        decision, ack, _ = self.p.evaluate(COMMAND, NOW)
        self.assertEqual(decision, EXECUTE)
        self.assertIsNone(ack)
        done = self.p.complete(COMMAND["command_id"], NOW + 100)
        ACK_SCHEMA.validate(done)
        self.assertEqual(done["status"], "completed")

    def test_completed_ack_matches_contract_example(self):
        example = json.loads((CONTRACTS / "examples" / "ack-light-on.json").read_text(encoding="utf-8"))
        built = build_ack(example["command_id"], "completed", example["recorded_at_ms"])
        self.assertEqual(built, example)

    def test_actuator_failure_ack(self):
        self.p.evaluate(COMMAND, NOW)
        ack = self.p.complete(COMMAND["command_id"], NOW, success=False)
        ACK_SCHEMA.validate(ack)
        self.assertEqual(ack["status"], "failed")

    def test_duplicate_is_ignored_without_second_ack(self):
        self.p.evaluate(COMMAND, NOW)
        decision, ack, _ = self.p.evaluate(COMMAND, NOW)
        self.assertEqual(decision, IGNORE)
        self.assertIsNone(ack)

    def test_rejected_command_is_not_reprocessed(self):
        expired = command(command_id="cmd_lighting_exp1")
        self.p.evaluate(expired, COMMAND["expires_at_ms"] + 1)
        decision, _, _ = self.p.evaluate(expired, NOW)
        self.assertEqual(decision, IGNORE)

    def test_expired_command_rejected(self):
        self.assert_rejected(COMMAND, "EXPIRED", now=COMMAND["expires_at_ms"] + 1)

    def test_command_from_the_future_rejected(self):
        future = command(created_at_ms=NOW + 60_000, expires_at_ms=NOW + 70_000)
        self.assert_rejected(future, "CREATED_IN_FUTURE")

    def test_wrong_device_rejected(self):
        self.assert_rejected(command(device_id="garage"), "WRONG_DEVICE")

    def test_unsupported_actions_rejected(self):
        for i, action in enumerate(("unlock", "arm", "toggle", "")):
            with self.subTest(action=action):
                self.assert_rejected(command(command_id=f"cmd_lighting_act{i}", action=action),
                                     "UNSUPPORTED_ACTION")

    def test_face_source_rejected(self):
        self.assert_rejected(command(source="face"), "UNSUPPORTED_SOURCE")

    def test_assistant_source_allowed(self):
        decision, _, _ = self.p.evaluate(command(source="assistant"), NOW)
        self.assertEqual(decision, EXECUTE)

    def test_malformed_commands_rejected(self):
        cases = {
            "missing_field": {k: v for k, v in COMMAND.items() if k != "action"},
            "extra_field": command(parameters={"brightness": 5}),
            "not_pending": command(status="completed"),
            "bad_version": command(version="2.0"),
            "expiry_before_creation": command(expires_at_ms=COMMAND["created_at_ms"] - 1),
            "string_timestamp": command(created_at_ms="1795219200000"),
        }
        for i, (name, cmd) in enumerate(cases.items()):
            cmd["command_id"] = f"cmd_lighting_bad{i}"
            with self.subTest(case=name):
                self.assert_rejected(cmd, "INVALID_COMMAND")

    def test_unusable_command_id_is_ignored(self):
        for bad_id in (None, "short", "has space in it", "x" * 65):
            with self.subTest(bad_id=bad_id):
                decision, ack, _ = self.p.evaluate(command(command_id=bad_id), NOW)
                self.assertEqual(decision, IGNORE)
                self.assertIsNone(ack)

    def test_rtdb_key_mismatch_is_ignored(self):
        decision, _, _ = self.p.evaluate(COMMAND, NOW, path_command_id="cmd_other_123")
        self.assertEqual(decision, IGNORE)

    def test_dedupe_cache_is_bounded(self):
        for i in range(6):
            self.p.evaluate(command(command_id=f"cmd_lighting_n{i:03d}"), NOW)
        self.assertEqual(len(self.p._seen), 4)
        self.assertFalse(self.p.seen("cmd_lighting_n000"))
        self.assertTrue(self.p.seen("cmd_lighting_n005"))
        # Even if an old ID falls out of the cache, expiry still blocks replay.
        old = command(command_id="cmd_lighting_n000")
        decision, _, reason = self.p.evaluate(old, COMMAND["expires_at_ms"] + 1)
        self.assertEqual((decision, reason), (REJECT, "EXPIRED"))


if __name__ == "__main__":
    unittest.main()
