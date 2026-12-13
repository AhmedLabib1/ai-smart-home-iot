"""Assign a device identity (or clear legacy claims) on Firebase Auth.

For full-control homeowner access, use authorize_home_user.py instead.
"""

import argparse
import os
import re

import firebase_admin
from firebase_admin import auth, exceptions
from google.auth.exceptions import GoogleAuthError

DEVICES = ("door", "garage", "lighting", "climate", "security")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, help="Cloud Firebase project ID")
    parser.add_argument("uid", help="Existing UID from the project's Authentication page")
    parser.add_argument("assignment", choices=("human",) + DEVICES)
    args = parser.parse_args()

    if args.project.startswith("demo-") or not re.fullmatch(
        r"[a-z][a-z0-9-]{4,28}[a-z0-9]", args.project
    ):
        parser.error("Provide an explicit cloud Firebase project ID.")
    if "FIREBASE_AUTH_EMULATOR_HOST" in os.environ:
        parser.error("Clear FIREBASE_AUTH_EMULATOR_HOST before managing cloud accounts.")

    app = firebase_admin.initialize_app(options={"projectId": args.project})
    try:
        user = auth.get_user(args.uid, app=app)
        claims = dict(user.custom_claims or {})
        claims.pop("role", None)
        claims.pop("device_id", None)
        if args.assignment in DEVICES:
            claims["device_id"] = args.assignment
        auth.set_custom_user_claims(user.uid, claims, app=app)
    except auth.UserNotFoundError:
        parser.exit(1, f"UID not found in {args.project}.\n")
    except (exceptions.FirebaseError, GoogleAuthError) as error:
        parser.exit(1, f"Could not assign access in {args.project}: {error}\n")
    finally:
        firebase_admin.delete_app(app)

    print(
        f"Identity {args.assignment} set for {args.uid} in {args.project}. "
        "For human home access, separately approve the UID using authorize_home_user.py."
    )


if __name__ == "__main__":
    main()
