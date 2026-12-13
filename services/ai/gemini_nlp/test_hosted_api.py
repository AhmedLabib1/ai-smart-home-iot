"""Offline hosted API security tests. No actual Firebase or Groq connections."""
import os
import sys
from types import ModuleType
import unittest
from unittest.mock import Mock, patch

try:
    from fastapi.testclient import TestClient
except ImportError as exc:
    raise unittest.SkipTest("Install requirements-hosted.txt for HTTP API tests") from exc

# Import as a package, the way uvicorn imports it in production.
from services.ai.gemini_nlp import hosted_api as hosted
from services.ai.gemini_nlp.groq_client import GroqNLPError


class HostedSecurityTests(unittest.TestCase):
    def setUp(self):
        hosted.app.dependency_overrides.clear()
        hosted.limiter.events.clear()

    def tearDown(self):
        hosted.app.dependency_overrides.clear()
        hosted.limiter.events.clear()

    def test_no_bearer_token_denied_before_provider(self):
        with TestClient(hosted.app) as client, patch.object(hosted, "interpret") as classify:
            response = client.post("/v1/assistant/interpret", json={"text": "lock the door"})
        self.assertEqual(response.status_code, 401)
        classify.assert_not_called()

    def test_invalid_device_claims_denied(self):
        with self.assertRaises(hosted.HTTPException) as err:
            hosted._require_approved_claims({"uid": "device123", "device_id": "lighting"})
        self.assertEqual(err.exception.status_code, 403)

    def test_invalid_uids_denied(self):
        for uid in (None, "a/b", "with space", "", "x" * 129):
            with self.subTest(uid=uid), self.assertRaises(hosted.HTTPException):
                hosted._require_approved_claims({"uid": uid})

    def test_approved_human_uid(self):
        self.assertEqual(hosted._require_approved_claims({"uid": "human_uid-1"}), "human_uid-1")

    def test_home_access_false_blocks_user(self):
        fake_admin = ModuleType("firebase_admin")
        fake_auth = ModuleType("firebase_admin.auth")
        fake_db = ModuleType("firebase_admin.db")
        fake_auth.verify_id_token = Mock(return_value={"uid": "approved-1"})
        for kind in ("InvalidIdTokenError", "ExpiredIdTokenError", "RevokedIdTokenError", "UserDisabledError"):
            setattr(fake_auth, kind, type(kind, (Exception,), {}))
        fake_db.reference = Mock(return_value=Mock(get=Mock(return_value=False)))
        fake_admin.auth, fake_admin.db = fake_auth, fake_db
        with patch.dict(sys.modules, {"firebase_admin": fake_admin,
                                      "firebase_admin.auth": fake_auth, "firebase_admin.db": fake_db}), \
             patch.object(hosted, "_firebase_app", return_value=object()):
            with self.assertRaises(hosted.HTTPException) as err:
                hosted._verified_member("fake-token")
        self.assertEqual(err.exception.status_code, 403)
        fake_db.reference.assert_called_once()
        self.assertEqual(fake_db.reference.call_args.args[0], "/home_access/approved-1")
        self.assertTrue(fake_auth.verify_id_token.call_args.kwargs["check_revoked"])

    def test_home_access_true_allows_user(self):
        fake_admin = ModuleType("firebase_admin")
        fake_auth = ModuleType("firebase_admin.auth")
        fake_db = ModuleType("firebase_admin.db")
        fake_auth.verify_id_token = Mock(return_value={"uid": "owner-123"})
        fake_db.reference = Mock(return_value=Mock(get=Mock(return_value=True)))
        fake_admin.auth, fake_admin.db = fake_auth, fake_db
        with patch.dict(sys.modules, {"firebase_admin": fake_admin,
                                      "firebase_admin.auth": fake_auth, "firebase_admin.db": fake_db}), \
             patch.object(hosted, "_firebase_app", return_value=object()):
            self.assertEqual(hosted._verified_member("test-jwt"), "owner-123")
        self.assertTrue(fake_auth.verify_id_token.call_args.kwargs["check_revoked"])
        self.assertEqual(fake_db.reference.call_args.args[0], "/home_access/owner-123")

    def test_missing_server_key_fails_before_provider_call(self):
        hosted.app.dependency_overrides[hosted.require_approved_user] = lambda: "approved-1"
        with TestClient(hosted.app) as client, patch.dict(os.environ, {"GROQ_API_KEY": ""}), \
             patch.object(hosted, "interpret") as classify:
            response = client.post("/v1/assistant/interpret", json={"text": "lock the door"})
        self.assertEqual(response.status_code, 503)
        classify.assert_not_called()

    def test_intent_only_success_and_sensitive_confirmation(self):
        hosted.app.dependency_overrides[hosted.require_approved_user] = lambda: "approved-1"
        stub = {"device_id": "door", "action": "unlock", "needs_confirmation": True,
                "message": "Unlock demo servo", "executed": False}
        with TestClient(hosted.app) as client, \
             patch.dict(os.environ, {"GROQ_API_KEY": "offline-private-test-key"}), \
             patch.object(hosted, "interpret", return_value=stub) as classify:
            response = client.post("/v1/assistant/interpret", json={"text": "افتح الباب"})
        self.assertEqual(response.status_code, 200)
        self.assertEqual(response.json(), stub)
        classify.assert_called_once_with("افتح الباب", "offline-private-test-key", timeout=8)

    def test_provider_failure_fails_closed(self):
        hosted.app.dependency_overrides[hosted.require_approved_user] = lambda: "approved-1"
        with TestClient(hosted.app) as client, \
             patch.dict(os.environ, {"GROQ_API_KEY": "test-only-key"}), \
             patch.object(hosted, "interpret", side_effect=GroqNLPError("HTTP 503", category="temporary_failure")):
            response = client.post("/v1/assistant/interpret", json={"text": "lock the door"})
        self.assertEqual(response.status_code, 503)
        self.assertIn("No command was executed", response.json()["detail"])

    def test_input_restrictions_and_no_confirmation_override(self):
        hosted.app.dependency_overrides[hosted.require_approved_user] = lambda: "approved-1"
        with TestClient(hosted.app) as client, patch.object(hosted, "interpret") as classify:
            too_long = client.post("/v1/assistant/interpret", json={"text": "x" * 251})
            payload_override = client.post("/v1/assistant/interpret",
                                           json={"text": "lock door", "confirmed": True})
            blank = client.post("/v1/assistant/interpret", json={"text": "  "})
        self.assertEqual(too_long.status_code, 422)
        self.assertEqual(payload_override.status_code, 422)
        self.assertEqual(blank.status_code, 422)
        classify.assert_not_called()

    def test_local_throttle_enforces_limit(self):
        local = hosted._LocalLimiter(limit=2, window=60)
        with patch.object(hosted, "monotonic", side_effect=[0, 1, 2, 63]):
            self.assertTrue(local.allow("one"))
            self.assertTrue(local.allow("one"))
            self.assertFalse(local.allow("one"))
            self.assertTrue(local.allow("one"))


if __name__ == "__main__":
    unittest.main()
