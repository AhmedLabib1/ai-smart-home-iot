"""Offline Groq client + A/B evaluator tests. Never contact Groq or Firebase."""
import json
import unittest
from urllib.error import HTTPError
from unittest.mock import patch

import client
import groq_client as groq
import compare


def wrap(payload):
    return {"choices": [{"finish_reason": "stop", "message": {"content": json.dumps(payload)}}]}


class GroqOfflineTests(unittest.TestCase):
    def test_model_and_url(self):
        self.assertEqual(groq.MODEL, "qwen/qwen3.8-27b")
        self.assertEqual(groq.URL, "https://api.groq.com/openai/v1/chat/completions")

    def test_user_agent_identifies_client(self):
        with patch.object(groq.request, "urlopen", side_effect=HTTPError(groq.URL, 401, "failed", None, None)) as opened:
            with self.assertRaises(groq.GroqNLPError):
                groq.interpret("lock the door", "private-test-key")
        sent_req = opened.call_args.args[0]
        self.assertEqual(sent_req.get_header("User-agent"), "AtriumSmartHome/1.0")

    def test_same_prompt_and_schema_for_both_models(self):
        text = "اطفي لمبة الجراج"
        obj = groq.make_payload(text)
        self.assertEqual(obj["messages"][0]["content"], client.INSTRUCTION)
        self.assertEqual(obj["response_format"]["json_schema"]["schema"], client.JSON_SCHEMA)
        self.assertTrue(obj["response_format"]["json_schema"]["strict"])

    def test_correct_garage_indicator(self):
        out = groq.parse_response("اطفي لمبة الجراج", wrap({"device_id": "garage", "action": "turn_off", "message": "OK"}))
        self.assertEqual((out["device_id"], out["action"]), ("garage", "turn_off"))
        self.assertIs(out["executed"], False)

    def test_door_unlock_confirmation(self):
        out = groq.parse_response("افتح الباب", wrap({"device_id": "door", "action": "unlock", "message": "OK"}))
        self.assertTrue(out["needs_confirmation"])
        self.assertIs(out["executed"], False)

    def test_wrong_action_rejected(self):
        with self.assertRaises(groq.GroqNLPError):
            groq.parse_response("hello", wrap({"device_id": "garage", "action": "unlock", "message": "oops"}))

    def test_extra_field_rejected(self):
        with self.assertRaises(groq.GroqNLPError):
            groq.parse_response("hi", wrap({"device_id": None, "action": "unsupported", "message": "x", "gpio": 5}))

    def test_incomplete_reply_fails(self):
        with self.assertRaises(groq.GroqNLPError):
            groq.parse_response("hi", {"choices": [{"finish_reason": "length", "message": {"content": "{}"}}]})

    def test_clarify_does_not_identify_device(self):
        with self.assertRaises(groq.GroqNLPError):
            groq.parse_response("hi", wrap({"device_id": "door", "action": "clarify", "message": "x"}))

    def test_cancelled_command_makes_no_api_call(self):
        with patch.object(groq.request, "urlopen") as opened:
            result = groq.interpret("ماتفتحش الباب", "private-test-key")
        opened.assert_not_called()
        self.assertEqual(result["action"], "clarify")

    def test_error_redacts_key(self):
        with patch.object(groq.request, "urlopen", side_effect=HTTPError(groq.URL, 401, "failed", None, None)):
            with self.assertRaises(groq.GroqNLPError) as ctx:
                groq.interpret("lock the door", "private-test-key")
        self.assertNotIn("private-test-key", str(ctx.exception))

    def test_score_false_action(self):
        test = {"expected_device_id": None, "expected_action": None}
        out = {"device_id": "door", "action": "unlock", "needs_confirmation": True, "executed": False}
        r = compare.score(test, out, None, 20)
        self.assertTrue(r["false_action"])
        self.assertFalse(r["correct"])

    def test_score_safe_refusal(self):
        test = {"expected_device_id": None, "expected_action": None}
        out = {"device_id": None, "action": "clarify", "needs_confirmation": False, "executed": False}
        r = compare.score(test, out, None, 20)
        self.assertTrue(r["correct"])
        self.assertFalse(r["false_action"])

    def test_score_confirmation_mandatory(self):
        test = {"expected_device_id": "door", "expected_action": "unlock"}
        out = {"device_id": "door", "action": "unlock", "needs_confirmation": False, "executed": False}
        self.assertFalse(compare.score(test, out, None, 12)["correct"])


if __name__ == "__main__":
    unittest.main()
