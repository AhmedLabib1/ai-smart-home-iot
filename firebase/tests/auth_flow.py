"""Exercise an email sign-in and command/ACK exchange on the isolated QA emulators."""

import os
import secrets
import uuid

import firebase_admin
from firebase_admin import auth, db
import requests

PROJECT = "demo-smart-home-qa"
AUTH_HOST = "127.0.0.1:19099"
DATABASE = "http://127.0.0.1:19000"
os.environ["FIREBASE_AUTH_EMULATOR_HOST"] = AUTH_HOST
os.environ["FIREBASE_DATABASE_EMULATOR_HOST"] = "127.0.0.1:19000"


def sign_in(session, app, created, claims):
    email = f"{uuid.uuid4().hex}@example.test"
    password = secrets.token_urlsafe(24)
    account = auth.create_user(email=email, password=password, app=app)
    created.append(account.uid)
    if claims:
        auth.set_custom_user_claims(account.uid, claims, app=app)
    url = f"http://{AUTH_HOST}/identitytoolkit.googleapis.com/v1/accounts:signInWithPassword"
    response = session.post(url, params={"key": "demo-key"}, json={
        "email": email, "password": password, "returnSecureToken": True
    }, timeout=10)
    response.raise_for_status()
    token = response.json()["idToken"]
    decoded = auth.verify_id_token(token, app=app)
    assert decoded["uid"] == account.uid and all(decoded[k] == v for k, v in claims.items())
    return account.uid, token


def main():
    import time

    app = firebase_admin.initialize_app(options={
        "projectId": PROJECT,
        "databaseURL": "https://demo-smart-home-qa-default-rtdb.firebaseio.com",
    })
    created = []
    with requests.Session() as session:
        def request(method, path, token, expected, payload=None):
            response = session.request(method, f"{DATABASE}/{path}.json",
                                       params={"ns": f"{PROJECT}-default-rtdb", "auth": token},
                                       json=payload, timeout=10)
            if response.status_code != expected:
                raise AssertionError(f"{method} {path}: expected {expected}, got {response.status_code}")
            return response.json()

        try:
            user_uid, user = sign_in(session, app, created, {})
            second_uid, second = sign_in(session, app, created, {})
            _, door = sign_in(session, app, created, {"device_id": "door"})
            db.reference("home_access/" + user_uid, app=app).set(True)
            db.reference("home_access/" + second_uid, app=app).set(True)
            command_id = uuid.uuid4().hex
            path = f"devices/door/commands/{command_id}"
            now = int(time.time() * 1000)
            cmd = dict(version="1.0", device_id="door", command_id=command_id, action="unlock",
                       source="manual", requested_by=user_uid, status="pending",
                       created_at_ms=now, expires_at_ms=now + 10000)
            request("PUT", path, user, 200, cmd)
            assert request("GET", path, door, 200)["action"] == "unlock"
            ack_path = f"devices/door/acks/{command_id}"
            reply = dict(version="1.0", device_id="door", command_id=command_id,
                         status="completed", recorded_at_ms=int(time.time() * 1000))
            request("PUT", ack_path, door, 200, reply)
            assert request("GET", ack_path, second, 200)["status"] == "completed"
            print("Role-free homeowner sign-in and command/ACK exchange passed.")
        finally:
            for uid in created:
                db.reference("home_access/" + uid, app=app).delete()
                auth.delete_user(uid, app=app)
            firebase_admin.delete_app(app)


if __name__ == "__main__":
    main()
