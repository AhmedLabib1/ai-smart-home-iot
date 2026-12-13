"""Offline transient-error tests. Simulated Groq; no credentials or hardware."""
import json
import unittest
from urllib.error import HTTPError, URLError
from unittest.mock import patch

import groq_client as groq


class _Response:
    status = 200

    def __init__(self, output):
        self.body = json.dumps({"choices": [{"finish_reason": "stop", "message": {
            "content": json.dumps(output)}}]}).encode("utf-8")

    def __enter__(self):
        return self

    def __exit__(self, *_args):
        return False

    def read(self, _max_bytes):
        return self.body


def _failure(code, retry_after=None):
    headers = {} if retry_after is None else {"Retry-After": retry_after}
    return HTTPError(groq.URL, code, "test", headers, None)


SUCCESS = {"device_id": "door", "action": "lock", "message": "OK"}


class BoundedReliabilityTests(unittest.TestCase):
    def test_503_retries_once_then_succeeds(self):
        with patch.object(groq.request, "urlopen", side_effect=[_failure(503), _Response(SUCCESS)]) as opened, \
             patch.object(groq.time, "sleep") as sleep:
            out = groq.interpret("lock the door", "test-only-key")
        self.assertEqual(out["action"], "lock")
        self.assertIs(out["executed"], False)
        self.assertEqual(opened.call_count, 2)
        sleep.assert_called_once_with(0.5)

    def test_429_short_retry_after_retries(self):
        with patch.object(groq.request, "urlopen", side_effect=[_failure(429, "1"), _Response(SUCCESS)]) as opened, \
             patch.object(groq.time, "sleep") as sleep:
            out = groq.interpret("lock the door", "test-only-key")
        self.assertEqual(out["action"], "lock")
        self.assertEqual(opened.call_count, 2)
        sleep.assert_called_once_with(1.0)

    def test_429_large_retry_after_never_waits(self):
        with patch.object(groq.request, "urlopen", side_effect=_failure(429, "120")) as opened, \
             patch.object(groq.time, "sleep") as sleep:
            with self.assertRaises(groq.GroqNLPError) as ctx:
                groq.interpret("lock the door", "test-only-key")
        self.assertEqual(ctx.exception.category, "rate_limit")
        self.assertEqual(opened.call_count, 1)
        sleep.assert_not_called()

    def test_429_no_retry_after_never_retries(self):
        with patch.object(groq.request, "urlopen", side_effect=_failure(429)) as opened:
            with self.assertRaises(groq.GroqNLPError):
                groq.interpret("lock the door", "test-only-key")
        self.assertEqual(opened.call_count, 1)

    def test_401_403_and_400_never_retry(self):
        for code in (400, 401, 403, 404):
            with self.subTest(code=code):
                with patch.object(groq.request, "urlopen", side_effect=_failure(code)) as opened, \
                     patch.object(groq.time, "sleep") as sleep:
                    with self.assertRaises(groq.GroqNLPError) as ctx:
                        groq.interpret("lock the door", "private-key")
                self.assertNotIn("private-key", str(ctx.exception))
                self.assertEqual(opened.call_count, 1)
                sleep.assert_not_called()

    def test_network_error_retries(self):
        with patch.object(groq.request, "urlopen", side_effect=[URLError("offline"), _Response(SUCCESS)]) as opened, \
             patch.object(groq.time, "sleep") as sleep:
            out = groq.interpret("lock the door", "test-only-key")
        self.assertEqual(out["device_id"], "door")
        self.assertEqual(opened.call_count, 2)
        self.assertEqual(sleep.call_count, 1)

    def test_second_503_fails_closed(self):
        with patch.object(groq.request, "urlopen", side_effect=_failure(503)) as opened:
            with self.assertRaises(groq.GroqNLPError) as ctx:
                groq.interpret("lock the door", "test-only-key")
        self.assertEqual(ctx.exception.category, "temporary_failure")
        self.assertEqual(opened.call_count, 2)

    def test_untrusted_model_reply_is_not_retried(self):
        invalid = {"device_id": "door", "action": "turn_on", "message": "BAD"}
        with patch.object(groq.request, "urlopen", return_value=_Response(invalid)) as opened:
            with self.assertRaises(groq.GroqNLPError) as ctx:
                groq.interpret("lock the door", "test-only-key")
        self.assertEqual(ctx.exception.category, "unsafe_output")
        self.assertEqual(opened.call_count, 1)

    def test_precheck_never_sends_api_call(self):
        with patch.object(groq.request, "urlopen") as opened:
            out = groq.interpret("Do not unlock the door", "test-only-key")
        opened.assert_not_called()
        self.assertIs(out["executed"], False)
        self.assertEqual(out["action"], "clarify")

    def test_header_preserved_after_retries(self):
        with patch.object(groq.request, "urlopen", side_effect=_failure(401)) as opened:
            with self.assertRaises(groq.GroqNLPError):
                groq.interpret("lock the door", "test-only-key")
        req = opened.call_args.args[0]
        self.assertEqual(req.get_header("User-agent"), "AtriumSmartHome/1.0")


if __name__ == "__main__":
    unittest.main()
