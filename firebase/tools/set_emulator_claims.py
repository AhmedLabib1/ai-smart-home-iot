"""Assign an ESP32 device identity or approve a local Auth Emulator homeowner."""

import argparse
import os

import firebase_admin
from firebase_admin import auth, db, exceptions

DEVICES = ("door", "garage", "lighting", "climate", "security")


def assign_claims(uid: str, assignment: str) -> None:
    if assignment != "human" and assignment not in DEVICES:
        raise ValueError("Unknown account type")
    os.environ["FIREBASE_AUTH_EMULATOR_HOST"] = "127.0.0.1:9099"
    os.environ["FIREBASE_DATABASE_EMULATOR_HOST"] = "127.0.0.1:9000"
    app = firebase_admin.initialize_app(options={
        "projectId": "demo-smart-home",
        "databaseURL": "https://demo-smart-home-default-rtdb.firebaseio.com",
    })
    try:
        auth.get_user(uid, app=app)
        auth.set_custom_user_claims(
            uid, {} if assignment == "human" else {"device_id": assignment}, app=app)
        access = db.reference("home_access/" + uid, app=app)
        if assignment == "human":
            access.set(True)
        else:
            access.delete()
    finally:
        firebase_admin.delete_app(app)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("uid", help="Existing UID from the Authentication emulator")
    parser.add_argument("assignment", choices=("human",) + DEVICES)
    args = parser.parse_args()
    try:
        assign_claims(args.uid, args.assignment)
    except auth.UserNotFoundError:
        parser.exit(1, "UID not found in the demo-smart-home Auth Emulator.\n")
    except exceptions.FirebaseError as error:
        parser.exit(1, f"Auth Emulator error: {error}\n")
    print(f"Configured {args.assignment} for {args.uid}; sign in again.")


if __name__ == "__main__":
    main()
