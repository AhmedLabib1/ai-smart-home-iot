"""Grant the existing LIGHTING ESP32 permission to operate GARAGE as well.

The device keeps device_id='lighting'; this script never changes it. Only
an administrator with Firebase Admin SDK credentials can run this script.
Reboot the ESP32 afterwards so its refreshed ID token includes hub_garage.
"""

import argparse
import os
import re

import firebase_admin
from firebase_admin import auth


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True)
    parser.add_argument("--uid", required=True, help="UID of the existing ESP32 lighting account")
    parser.add_argument("--disable", action="store_true", help="Revoke GARAGE hub permission")
    args = parser.parse_args()
    if args.project.startswith("demo-") or not re.fullmatch(r"[a-z][a-z0-9-]{4,28}[a-z0-9]", args.project):
        parser.error("Use an explicit cloud Firebase project ID")
    if os.environ.get("FIREBASE_AUTH_EMULATOR_HOST"):
        parser.error("Un-set FIREBASE_AUTH_EMULATOR_HOST first")

    app = firebase_admin.initialize_app(options={"projectId": args.project})
    try:
        user = auth.get_user(args.uid, app=app)
        claims = dict(user.custom_claims or {})
        if claims.get("device_id") != "lighting":
            parser.error("Only the EXISTING device_id=lighting account may receive hub_garage")
        if args.disable:
            claims.pop("hub_garage", None)
        else:
            claims["hub_garage"] = True
        auth.set_custom_user_claims(user.uid, claims, app=app)
        print(("Revoked" if args.disable else "Granted") + " GARAGE hub access for ESP32 lighting UID in " + args.project)
        print("Reboot ESP32 after Firebase rules are deployed to refresh ID token")
    finally:
        firebase_admin.delete_app(app)


if __name__ == "__main__":
    main()
