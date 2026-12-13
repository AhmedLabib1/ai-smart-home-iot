"""Offline tests: no network requests or API key consumption."""

import json
import unittest
from unittest.mock import patch

import client


def wrap(payload):
    return {"candidates": [{"finishReason": "STOP", "content": {"parts": [{"text": json.dumps(payload)}]}}]}


class IntentSafetyTests(unittest.TestCase):
    def test_living_light(self):
        got = client.parse_response("اطفي نور الصالة", wrap({"device_id": "lighting", "action": "turn_off", "message": "OK"}))
        self.assertEqual((got["device_id"], got["action"], got["executed"]), ("lighting", "turn_off", False))

    def test_outdoor_light(self):
        got = client.parse_response("Turn on outdoor lights", wrap({"device_id": "lighting", "action": "turn_on_outdoor", "message": "OK"}))
        self.assertEqual(got["action"], "turn_on_outdoor")

    def test_ambiguous_lighting(self):
        got = client.parse_response("شغل النور", wrap({"device_id": "lighting", "action": "turn_on", "message": "OK"}))
        self.assertEqual(got["action"], "clarify")

    def test_sensitive_confirmation_always_added(self):
        got = client.parse_response("Unlock the front door", wrap({"device_id": "door", "action": "unlock", "message": "OK"}))
        self.assertTrue(got["needs_confirmation"])
        self.assertFalse(got["executed"])

    def test_security_disarm_requires_confirmation(self):
        got = client.parse_response("Disarm security", wrap({"device_id": "security", "action": "disarm", "message": "OK"}))
        self.assertTrue(got["needs_confirmation"])

    def test_wrong_pair_fails(self):
        with self.assertRaises(client.GeminiNLPError):
            client.parse_response("open", wrap({"device_id": "garage", "action": "unlock", "message": "OK"}))

    def test_unsupported_device_fails(self):
        with self.assertRaises(client.GeminiNLPError):
            client.parse_response("open", wrap({"device_id": "window", "action": "turn_on", "message": "OK"}))

    def test_unexpected_model_field_fails(self):
        with self.assertRaises(client.GeminiNLPError):
            client.parse_response("hi", wrap({"device_id": None, "action": "clarify", "message": "x", "gpio": 5}))

    def test_interrupted_model_fails(self):
        with self.assertRaises(client.GeminiNLPError):
            client.parse_response("hi", {"candidates": [{"finishReason": "MAX_TOKENS", "content": {"parts": []}}]})

    def test_precheck_cancellation(self):
        self.assertEqual(client.precheck("Do not unlock the door")["action"], "clarify")
        self.assertEqual(client.precheck("اوعى تطفي نور الصالة")["action"], "clarify")

    def test_precheck_multi_action(self):
        self.assertEqual(client.precheck("Turn on fan and unlock door")["action"], "clarify")
        self.assertEqual(client.precheck("شغل المروحة واطفي نور الصالة")["action"], "clarify")

    def test_precheck_conditional(self):
        self.assertEqual(client.precheck("Turn on outdoor light at 8 tonight")["action"], "clarify")
        self.assertEqual(client.precheck("لو الجو حر شغل المروحة")["action"], "clarify")

    def test_precheck_size(self):
        self.assertEqual(client.precheck("x" * 251)["action"], "unsupported")
        self.assertEqual(client.precheck("")["action"], "clarify")

    def test_clarification_with_device_is_rejected(self):
        with self.assertRaises(client.GeminiNLPError):
            client.parse_response("hi", wrap({"device_id": "lighting", "action": "clarify", "message": "x"}))

    def test_negated_input_does_not_call_api(self):
        with patch.object(client.request, "urlopen") as urlopen:
            got = client.interpret("Do not unlock the door", "not-a-real-key")
        urlopen.assert_not_called()
        self.assertEqual(got["action"], "clarify")

    def test_api_key_not_in_error(self):
        from urllib.error import HTTPError
        with patch.object(client.request, "urlopen", side_effect=HTTPError(client.URL, 403, "denied", None, None)):
            with self.assertRaises(client.GeminiNLPError) as err:
                client.interpret("lock the front door", "secret-wont-print")
        self.assertNotIn("secret-wont-print", str(err.exception))


if __name__ == "__main__":
    unittest.main()
