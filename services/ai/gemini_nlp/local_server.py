"""Run the INTENT-ONLY API on localhost for Flutter debugging.

The Groq key is requested without echo and kept only in this Python process.
Firebase Admin credentials are read from outside the Git repository.
"""
from __future__ import annotations

import getpass
import json
import os
from pathlib import Path
from urllib.parse import urlparse


def _setting(label: str, default: str) -> str:
    value = input(f"{label} [{default}]: ").strip()
    return value or default


def main() -> None:
    print("Atrium Qwen backend (LOCAL DEBUG, INTENT ONLY, NO HARDWARE CONTROL)")
    project = _setting("Firebase project ID", "atrium-smart-home-iot")
    database = _setting(
        "Firebase RTDB URL",
        "https://atrium-smart-home-iot-default-rtdb.europe-west1.firebasedatabase.app",
    )
    parsed = urlparse(database)
    if parsed.scheme != "https" or not parsed.hostname or parsed.username or parsed.password:
        raise SystemExit("Use the HTTPS URL from the Firebase Realtime Database console.")

    # Use the one already secured outside the repository, if unambiguous.
    secrets = Path.home() / "atrium-secrets"
    candidates = sorted(secrets.glob("*-firebase-adminsdk-*.json"))
    default_path = str(candidates[0]) if len(candidates) == 1 else ""
    if default_path:
        print("Found a Firebase Admin credentials file in ~/atrium-secrets.")
        path_text = _setting("Service account JSON path", default_path)
    else:
        path_text = input("Service account JSON path: ").strip()
    credentials = Path(path_text.strip('"')).expanduser().resolve()
    if not credentials.is_file():
        raise SystemExit("Firebase service account file not found.")
    try:
        metadata = json.loads(credentials.read_text(encoding="utf-8"))
    except (ValueError, OSError):
        raise SystemExit("Invalid Firebase service account file.") from None
    if metadata.get("project_id") != project or metadata.get("type") != "service_account":
        raise SystemExit("Service account does not match the chosen Firebase project.")

    groq_key = getpass.getpass("Groq API key (hidden; not saved): ").strip()
    if not groq_key:
        raise SystemExit("A Groq API key is required.")
    os.environ["GOOGLE_APPLICATION_CREDENTIALS"] = str(credentials)
    os.environ["FIREBASE_PROJECT_ID"] = project
    os.environ["FIREBASE_DATABASE_URL"] = database
    os.environ["GROQ_API_KEY"] = groq_key
    print("Backend ready on localhost:8080. Stop with CTRL+C.")
    print("Only interprets intents. Does not dispatch any Firebase/device commands.")

    import uvicorn

    uvicorn.run("services.ai.gemini_nlp.hosted_api:app", host="127.0.0.1", port=8080)


if __name__ == "__main__":
    main()
