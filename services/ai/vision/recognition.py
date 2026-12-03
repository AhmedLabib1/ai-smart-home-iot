
"""Independent per-face recognition for the prototype display."""

from dataclasses import dataclass

import cv2
import numpy as np

from .config import MATCH_MARGIN, MATCH_THRESHOLD
from .embeddings import compare_embeddings
from .face_engine import FaceEngine
from .storage import Person, Template


@dataclass(frozen=True)
class Match:
    status: str
    similarity: float | None = None
    person: Person | None = None

    @property
    def label(self) -> str:
        return self.person.name if self.person else self.status


@dataclass(frozen=True)
class FaceResult:
    box: tuple[int, int, int, int]
    match: Match


def recognize_face(
    embedding: np.ndarray, templates: tuple[Template, ...],
    threshold: float = MATCH_THRESHOLD, margin: float = MATCH_MARGIN,
) -> Match:
    """Return a match, unknown, or inconclusive result using cosine similarity."""
    if not -1 <= threshold <= 1 or not 0 <= margin <= 2:
        raise ValueError("Invalid cosine match threshold or margin.")
    scores = sorted(
        ((compare_embeddings(embedding, item.embedding), item.person) for item in templates),
        key=lambda entry: entry[0], reverse=True,
    )
    if not scores:
        return Match("Unknown")
    score, person = scores[0]
    if score < threshold:
        return Match("Unknown", score)
    if len(scores) > 1 and score - scores[1][0] < margin:
        return Match("Inconclusive", score)
    return Match("Matched", score, person)


def recognize_frame(
    engine: FaceEngine, frame: np.ndarray, templates: tuple[Template, ...],
) -> tuple[FaceResult, ...]:
    """Evaluate each detection independently, including low-quality faces."""
    results = []
    for face in engine.detect_faces(frame):
        if face.shape != (15,) or not np.isfinite(face[:4]).all():
            continue  # A detection without a usable bounding box cannot be displayed.
        try:
            embedding = engine.extract_embedding(frame, face)
        except (ValueError, cv2.error):
            match = Match("Inconclusive")
        else:
            match = recognize_face(embedding, templates)
        box = tuple(map(int, face[:4]))
        results.append(FaceResult(box, match))
    return tuple(results)
