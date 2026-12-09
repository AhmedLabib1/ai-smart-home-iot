"""Approve or revoke a Firebase Auth UID for role-free Atrium homeowner access.

All approved human accounts have the SAME full manual/settings permissions.
This uses local Application Default Credentials with Firebase Admin privileges.
Never ship Admin SDK credentials to Flutter or ESP32.
"""

import argparse
import re

import firebase_admin
from firebase_admin import auth, db, exceptions
from google.auth.exceptions import GoogleAuthError

DEVICES = ("door", "garage", "lighting", "climate", "security")
DEFAULT_PROJECT = "atrium-smart-home-iot"
DEFAULT_DATABASE = (
    "https://atrium-smart-home-iot-default-rtdb.europe-west1.firebasedatabase.app"
)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", default=DEFAULT_PROJECT)
    parser.add_argument("--database-url", default=None)
    target = parser.add_mutually_exclusive_group(required=True)
    target.add_argument("--uid", help="Existing UID in Firebase Authentication")
    target.add_argument("--email", help="Email address of an existing Auth user")
    parser.add_argument("--revoke", action="store_true", help="Remove this UID from the approved home")
    args = parser.parse_args()

    if not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", args.project):
        parser.error("Enter a valid Firebase Cloud project ID")
    if args.project != DEFAULT_PROJECT and not args.database_url:
        parser.error("Other projects require an explicit --database-url")
    import os
    if "FIREBASE_AUTH_EMULATOR_HOST" in os.environ or "FIREBASE_DATABASE_EMULATOR_HOST" in os.environ:
        parser.error("Remove emulator environment variables before using this cloud tool")

    app = firebase_admin.initialize_app(options={
        "projectId": args.project,
        "databaseURL": args.database_url or DEFAULT_DATABASE,
    })
    try:
        user = auth.get_user(args.uid, app=app) if args.uid else auth.get_user_by_email(args.email, app=app)
        if not args.revoke and (user.custom_claims or {}).get("device_id") in DEVICES:
            parser.error("This account is an ESP32 device identity; only approve human accounts")
        location = db.reference("home_access/" + user.uid, app=app)
        if args.revoke:
            location.delete()
            print(f"Revoked home access for UID {user.uid} in {args.project}.")
        else:
            location.set(True)
            print(f"Approved home access for UID {user.uid} in {args.project}. No roles required.")
    except auth.UserNotFoundError:
        parser.exit(1, "Firebase Authentication account not found.\n")
    except (exceptions.FirebaseError, GoogleAuthError) as error:
        parser.exit(1, f"Cloud access update failed: {error}\n")
    finally:
        firebase_admin.delete_app(app)


if __name__ == "__main__":
    main()
