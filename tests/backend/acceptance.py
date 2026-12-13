"""Run against disposable QA emulators with no camera, participants or hardware."""

import os
import secrets
from concurrent.futures import ThreadPoolExecutor
from contextlib import ExitStack
from contextlib import nullcontext
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import Mock, patch
from uuid import uuid4

import cv2
import numpy as np
from fastapi.testclient import TestClient
from firebase_admin import auth, db
import requests

from services.ai.api import app
from services.ai.vision.liveness import Challenge, Decision, verify_camera
from services.ai.vision.storage import Person, Template


class BackendAcceptance(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        directory = stack.enter_context(TemporaryDirectory())
        stack.enter_context(patch.dict(os.environ, {
            "FIREBASE_PROJECT_ID": "demo-smart-home-qa",
            "FIREBASE_DATABASE_URL": "https://demo-smart-home-qa-default-rtdb.firebaseio.com",
            "FIREBASE_AUTH_EMULATOR_HOST": "127.0.0.1:19099",
            "FIREBASE_DATABASE_EMULATOR_HOST": "127.0.0.1:19000", "M1_FACE_STORE": directory,
        }))
        self.client = stack.enter_context(TestClient(app))
        self.fb = app.state.firebase
        self.admin = self.sign_in(stack, {"role": "admin"})
        self.user = self.sign_in(stack, {"role": "user"})

    def sign_in(self, stack, claims):
        password = secrets.token_urlsafe(18)
        person = auth.create_user(email=uuid4().hex+"@example.test", password=password, app=self.fb)
        stack.callback(auth.delete_user, person.uid, app=self.fb)
        auth.set_custom_user_claims(person.uid, claims, app=self.fb)
        response = requests.post("http://127.0.0.1:19099/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword",
                                 params={"key": "demo"}, timeout=5,
                                 json={"email": person.email, "password": password, "returnSecureToken": True})
        response.raise_for_status()
        return {"Authorization": "Bearer " + response.json()["idToken"]}

    def test_dispatch_roles_confirmation_and_retries(self):
        route = "/v1/assistant/dispatch"
        body = dict(request_id=uuid4().hex, intent="unlock", device_id="door", confirmed=True)
        post = lambda headers, data: self.client.post(route, json=data, headers=headers)
        self.assertEqual(post({}, body).status_code, 401)
        self.assertEqual(post(self.user, body).status_code, 403)
        self.assertEqual(post(self.admin, dict(body, confirmed=False)).status_code, 403)
        self.assertEqual(post(self.admin, dict(body, intent="clarify")).status_code, 422)
        with ThreadPoolExecutor(2) as pool:
            replies = list(pool.map(lambda _: post(self.admin, body), range(2)))
        self.assertTrue(any(r.status_code == 202 for r in replies), [r.text for r in replies])
        self.assertTrue(all(r.status_code in (202, 409) for r in replies))
        accepted = next(r.json() for r in replies if r.status_code == 202)
        self.assertEqual(post(self.admin, body).json(), accepted)
        self.assertEqual(post(self.admin, dict(body, intent="lock")).status_code, 409)
        row = db.reference("devices/door/commands/" + accepted["command_id"], app=self.fb).get()
        self.assertEqual((row["source"], row["status"], row["expires_at_ms"] - row["created_at_ms"]),
                         ("assistant", "pending", 10_000))
        self.assertEqual(post(self.user, dict(body, intent="lock", confirmed=False)).status_code, 202)

    def test_enroll_verify_revoke(self):
        enroll = "/v1/faces/enrollments"
        verify = "/v1/faces/verify-demo"
        post = lambda rid: self.client.post(verify, headers=self.admin,
                                            json={"request_id": rid, "consent_confirmed": True})
        self.assertEqual(self.client.get(enroll, headers=self.user).status_code, 403)
        empty = post(uuid4().hex)
        self.assertEqual(empty.json()["reason_code"], "not_authorized")
        self.assertTrue(db.reference("events/" + empty.json()["event_id"], app=self.fb).get())
        photo = cv2.imencode(".png", np.zeros((128, 128, 3), np.uint8))[1].tobytes()
        def upload(consent):
            return self.client.post(enroll, headers=self.admin,
                                    files={"photo": ("test.png", photo, "image/png")},
                                    data={"display_name": "QA", "consent_confirmed": consent})
        self.assertEqual(upload("false").status_code, 422)
        self.assertEqual(upload("true").status_code, 422)  # actual detector on a blank frame
        with patch("services.ai.api.FaceEngine.enrollment_embedding", return_value=np.eye(128)[0]):
            enrolled = upload("true")
        self.assertEqual(enrolled.status_code, 201, enrolled.text)
        person = enrolled.json()["person_id"]
        self.assertEqual(self.client.get(enroll, headers=self.admin).json(), [enrolled.json()])
        with patch("services.ai.api.verify_camera", return_value=Decision("allow_demo", "matched_and_checked", person)) as cam:
            rid = uuid4().hex
            result = post(rid).json()
            self.assertEqual(result["decision"], "allow_demo")
            self.assertEqual(post(rid).json(), result)
            cam.assert_called_once()
            row = db.reference("devices/door/commands/" + result["event_id"], app=self.fb).get()
            self.assertEqual((row["source"], row["action"]), ("face", "unlock"))
            self.assertEqual(self.client.delete(enroll + "/" + person, headers=self.admin).status_code, 204)
            self.assertEqual(post(uuid4().hex).json()["reason_code"], "not_authorized")
        self.assertEqual(app.state.store.load_templates(), ())
        self.assertEqual(self.client.delete(enroll + "/" + person, headers=self.admin).status_code, 404)

    def test_stale_admin_role(self):
        token = self.admin["Authorization"].split()[1]
        uid = auth.verify_id_token(token, app=self.fb)["uid"]
        auth.set_custom_user_claims(uid, {"role": "user"}, app=self.fb)
        self.assertEqual(self.client.get("/v1/faces/enrollments", headers=self.admin).status_code, 403)

    def test_camera_unavailable_does_not_publish_command(self):
        route = "/v1/faces/verify-demo"
        before = db.reference("devices/door/commands", app=self.fb).get(shallow=True)
        body = {"request_id": uuid4().hex, "consent_confirmed": True}
        with patch("services.ai.api.verify_camera", side_effect=RuntimeError("unavailable")) as camera:
            self.assertEqual(self.client.post(route, headers=self.admin, json=body).status_code, 503)
            self.assertEqual(self.client.post(route, headers=self.admin, json=body).status_code, 503)
            camera.assert_called_once()
        self.assertEqual(db.reference("devices/door/commands", app=self.fb).get(shallow=True), before)


class ChallengeTests(unittest.TestCase):
    def test_passive_check_vetoes_known_identity(self):
        vector = np.eye(128, dtype=np.float32)[0]
        templates = (Template(Person("local", "QA", "user", "now"), vector),)
        camera, engine, passive = Mock(), Mock(), Mock()
        camera.read.return_value = True, np.zeros((128, 128, 3), np.uint8)
        engine.detect_faces.return_value = (np.ones(15),)
        engine.extract_embedding.return_value = vector
        passive.score.return_value = 0.01
        with patch("services.ai.vision.liveness.open_camera", return_value=nullcontext(camera)), \
             patch("services.ai.vision.liveness.cv2") as display:
            display.waitKey.return_value = 13
            result = verify_camera(engine, passive, templates)
        self.assertEqual(result, Decision("deny", "liveness_failed"))

    def test_challenge_requires_movement_continuity_and_confirmation(self):
        c = Challenge()
        sign = 1 if c.direction == "right" else -1
        for when, pose in [(0, 0), (.4, 0), (.8, sign*.3), (1.2, sign*.3), (1.6, 0), (2.1, 0)]:
            self.assertIsNone(c.observe("first", pose, when, False))
        self.assertIsNone(c.observe("first", 0, 2.3, False))
        self.assertEqual(c.observe("other", 0, 2.4, True).decision, "deny")
        self.assertEqual(c.observe("first", 0, 2.5, True).decision, "allow_demo")


if __name__ == "__main__":
    unittest.main()
