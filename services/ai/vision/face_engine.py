
"""OpenCV face detection, quality screening, alignment, and feature extraction."""

from pathlib import Path

import cv2
import numpy as np

from .config import DETECTION_THRESHOLD, MINIMUM_FACE_SIZE, MODEL_DIRECTORY
from .embeddings import normalize_embedding
from .model_loader import SFACE, YUNET, model_path


def read_image(path: Path) -> np.ndarray:
    """Read a JPG or PNG from a local path, including Windows Unicode paths."""
    if path.suffix.lower() not in {".jpg", ".jpeg", ".png"}:
        raise ValueError("Select a JPG, JPEG, or PNG file.")
    raw = path.read_bytes()
    if not raw:
        raise ValueError("Image file is empty.")
    image = cv2.imdecode(np.frombuffer(raw, dtype=np.uint8), cv2.IMREAD_COLOR)
    if image is None:
        raise ValueError("Could not decode the image.")
    return image


class FaceEngine:
    """Hold one YuNet detector and one SFace recognizer for a local session."""

    def __init__(self, directory: Path = MODEL_DIRECTORY):
        yunet = model_path(directory, YUNET)
        sface = model_path(directory, SFACE)
        self.detector = cv2.FaceDetectorYN.create(str(yunet), "", (320, 320), DETECTION_THRESHOLD)
        self.recognizer = cv2.FaceRecognizerSF.create(str(sface), "")

    def detect_faces(self, frame: np.ndarray) -> tuple[np.ndarray, ...]:
        """Return YuNet rows containing a box, five landmarks, and confidence."""
        if (
            not isinstance(frame, np.ndarray)
            or frame.dtype != np.uint8
            or frame.ndim != 3
            or frame.shape[2] != 3
            or min(frame.shape[:2]) < 32
        ):
            raise ValueError("Expected a BGR uint8 image of at least 32 Ã— 32 pixels.")
        height, width = frame.shape[:2]
        self.detector.setInputSize((width, height))
        _, faces = self.detector.detect(frame)
        return () if faces is None else tuple(faces)

    def extract_embedding(self, frame: np.ndarray, face: np.ndarray) -> np.ndarray:
        """Align one detected face and return its normalized SFace embedding."""
        if face.shape != (15,) or not np.isfinite(face).all():
            raise ValueError("Invalid YuNet face row.")
        if min(face[2:4]) < MINIMUM_FACE_SIZE:
            raise ValueError("Move closer so the face is at least 64 pixels wide and tall.")
        aligned = self.recognizer.alignCrop(frame, face)
        gray = cv2.cvtColor(aligned, cv2.COLOR_BGR2GRAY)
        if not 35 <= gray.mean() <= 220 or cv2.Laplacian(gray, cv2.CV_64F).var() < 20:
            raise ValueError("Use a sharper image with even lighting.")
        return normalize_embedding(self.recognizer.feature(aligned))

    def enrollment_embedding(self, frame: np.ndarray) -> np.ndarray:
        """Accept exactly one detected face and run the normal quality checks."""
        faces = self.detect_faces(frame)
        if len(faces) != 1:
            raise ValueError(f"Expected exactly one face, detected {len(faces)}.")
        return self.extract_embedding(frame, faces[0])
