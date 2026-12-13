
"""OpenCV webcam capture and rendering for the local demo."""

from contextlib import contextmanager

import cv2
import numpy as np

from .face_engine import FaceEngine
from .recognition import recognize_frame
from .storage import FaceStore


@contextmanager
def open_camera(index: int):
    """Open the selected camera and release it on every exit path."""
    camera = cv2.VideoCapture(index)
    try:
        if not camera.isOpened():
            raise RuntimeError(f"Cannot open camera {index}. Check Windows camera permissions.")
        yield camera
    finally:
        camera.release()


def _read(camera) -> np.ndarray:
    ok, frame = camera.read()
    if not ok or frame is None:
        raise RuntimeError("Camera stopped delivering frames.")
    return frame


def capture_face(index: int = 0) -> np.ndarray | None:
    """Return a frame when Space is pressed, or None when Q closes capture."""
    with open_camera(index) as camera:
        try:
            while True:
                frame = _read(camera)
                preview = frame.copy()
                cv2.putText(preview, "Space: capture | Q: quit", (12, 26),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.65, (0, 255, 0), 2)
                cv2.imshow("Face enrollment", preview)
                key = cv2.waitKey(1) & 0xFF
                if key == 32:
                    return frame
                if key in (ord("q"), ord("Q"), 27):
                    return None
        finally:
            cv2.destroyAllWindows()


def run_camera(engine: FaceEngine, store: FaceStore, index: int = 0) -> None:
    """Display per-face matches until Q is pressed."""
    colors = {"Matched": (0, 200, 0), "Unknown": (0, 0, 255), "Inconclusive": (0, 220, 255)}
    with open_camera(index) as camera, store.watch_templates() as current_templates:
        try:
            while True:
                frame = _read(camera)
                results = recognize_frame(engine, frame, current_templates())
                for result in results:
                    x, y, width, height = result.box
                    match = result.match
                    color = colors[match.status]
                    label = match.label
                    if match.similarity is not None:
                        label += f" ({match.similarity:.2f})"
                    cv2.rectangle(frame, (x, y), (x + width, y + height), color, 2)
                    cv2.putText(frame, label, (max(x, 0), max(y - 8, 18)),
                                cv2.FONT_HERSHEY_SIMPLEX, 0.55, color, 2)
                cv2.putText(frame, f"Faces: {len(results)} | Q: quit", (12, 26),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.65, (255, 255, 255), 2)
                cv2.imshow("Local face recognition", frame)
                if cv2.waitKey(1) & 0xFF in (ord("q"), ord("Q"), 27):
                    return
        finally:
            cv2.destroyAllWindows()
