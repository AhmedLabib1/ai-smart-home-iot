
"""Command-line entry point for the standalone face prototype."""

import argparse
from collections.abc import Sequence
from pathlib import Path
import sqlite3

import cv2

from .camera import capture_face, run_camera
from .config import MODEL_DIRECTORY
from .face_engine import FaceEngine, read_image
from .model_loader import download_models
from .recognition import recognize_frame
from .storage import FaceStore


def main(argv: Sequence[str] | None = None) -> int:
    """Run one explicit local operation and return an exit status."""
    parser = argparse.ArgumentParser(description="Local YuNet and SFace recognition demo")
    parser.add_argument("--models", type=Path, default=MODEL_DIRECTORY)
    parser.add_argument("--camera", type=int, default=0)
    commands = parser.add_subparsers(dest="command", required=True)
    commands.add_parser("download-models", help="Verify or download the pinned ONNX files")
    commands.add_parser("list-users", help="Show registered participant metadata")
    admin = commands.add_parser("enroll-admin", help="Enroll the primary Admin using the webcam")
    admin.add_argument("--consent", required=True, action="store_true")
    user = commands.add_parser("enroll-user", help="Enroll from the webcam or a consented local image")
    user.add_argument("name")
    user.add_argument("--image", type=Path)
    user.add_argument("--consent", required=True, action="store_true")
    image = commands.add_parser("recognize-image", help="Print independent face matches in a local image")
    image.add_argument("image", type=Path)
    camera = commands.add_parser("webcam", help="Show live matching results for consenting participants")
    camera.add_argument("--consent", required=True, action="store_true")
    args = parser.parse_args(argv)

    try:
        if args.command == "download-models":
            for path in download_models(args.models):
                print(path)
            return 0
        store = FaceStore()
        if args.command == "list-users":
            for person in store.list_people():
                print(person.person_id, person.name, person.role, person.enrolled_at, sep="\t")
            return 0
        engine = FaceEngine(args.models)
        if args.command == "webcam":
            run_camera(engine, store, args.camera)
            return 0
        if args.command == "recognize-image":
            results = recognize_frame(engine, read_image(args.image), store.load_templates())
            print(f"Detected faces: {len(results)}")
            for face in results:
                score = face.match.similarity
                detail = "" if score is None else f" (cosine similarity {score:.3f})"
                print(f"{face.box}: {face.match.label}{detail}")
            return 0
        is_admin = args.command == "enroll-admin"
        if is_admin and any(person.role == "admin" for person in store.list_people()):
            raise ValueError("Admin is already registered.")
        image_path = None if is_admin else args.image
        frame = read_image(image_path) if image_path else capture_face(args.camera)
        if frame is None:
            print("Capture cancelled.")
            return 0
        person = store.enroll(
            "Admin" if is_admin else args.name, engine.enrollment_embedding(frame),
            consent=args.consent, admin=is_admin,
        )
        print(f"Enrolled {person.name} ({person.person_id}).")
        return 0
    except (OSError, RuntimeError, ValueError, sqlite3.Error, cv2.error) as exc:
        parser.exit(1, f"Error: {exc}\n")


if __name__ == "__main__":
    raise SystemExit(main())
