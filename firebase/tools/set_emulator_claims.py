"""Assign a role or device identity to an existing local Auth Emulator user."""

import argparse
import os

import firebase_admin
from firebase_admin import auth, exceptions

ROLES = ("admin", "user")
DEVICES = ("door", "garage", "lighting", "climate", "security")


def assign_claims(uid: str, assignment: str) -> None:
    """Replace the user's custom claims with exactly one supported assignment."""
    if assignment in ROLES:
        claims = {"role": assignment}
    elif assignment in DEVICES:
        claims = {"device_id": assignment}
    else:
        raise ValueError("Unknown role or device")

    os.environ["FIREBASE_AUTH_EMULATOR_HOST"] = "127.0.0.1:9099"
    app = firebase_admin.initialize_app(options={"projectId": "demo-smart-home"})
    try:
        auth.set_custom_user_claims(uid, claims, app=app)
    finally:
        firebase_admin.delete_app(app)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("uid", help="Existing UID from the Authentication emulator")
    parser.add_argument("assignment", choices=ROLES + DEVICES)
    args = parser.parse_args()
    try:
        assign_claims(args.uid, args.assignment)
    except auth.UserNotFoundError:
        parser.exit(1, "UID not found in the demo-smart-home Auth Emulator.\n")
    except exceptions.FirebaseError as error:
        parser.exit(1, f"Auth Emulator error: {error}\n")
    print(f"Assigned {args.assignment} to {args.uid}. Refresh the user's ID token.")


if __name__ == "__main__":
    main()
