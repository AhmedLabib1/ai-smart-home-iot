"""Laptop-only, interactive RGB challenge for the demonstration door."""

from dataclasses import dataclass
from secrets import choice
from time import monotonic

import cv2
import numpy as np

from .camera import open_camera
from .config import MODEL_DIRECTORY
from .model_loader import MINIFAS, model_path
from .recognition import recognize_face


class PassiveCheck:
    def __init__(self, directory=MODEL_DIRECTORY):
        self.net = cv2.dnn.readNetFromONNX(str(model_path(directory, MINIFAS)))

    def score(self, frame, face):
        # Match the original MiniFAS 2.7x crop and float BGR tensor.
        x, y, w, h = map(float, face[:4])
        height, width = frame.shape[:2]
        if w <= 0 or h <= 0:
            return 0.0
        scale = min(2.7, (width - 1) / w, (height - 1) / h)
        cw, ch = max(1, int(w * scale)), max(1, int(h * scale))
        left = int(np.clip(x + w / 2 - cw / 2, 0, width - cw))
        top = int(np.clip(y + h / 2 - ch / 2, 0, height - ch))
        crop = frame[top:top + ch, left:left + cw]
        self.net.setInput(cv2.dnn.blobFromImage(crop, size=(80, 80)))
        logits = self.net.forward().reshape(3)
        probs = np.exp(logits - logits.max())
        return float(probs[1] / probs.sum())  # upstream test.py: index 1 is live


@dataclass(frozen=True)
class Decision:
    decision: str
    reason: str
    person_id: str | None = None


class Challenge:
    def __init__(self):
        self.direction = choice(("left", "right"))
        self.prompts = ("Face forward", f"Turn your nose to the {self.direction} on screen",
                        "Face forward again", "Press ENTER to confirm demo unlock")
        self.stage = 0
        self.since = None
        self.identity = None

    def observe(self, identity, nose_offset, when, confirmed):
        if self.identity is not None and self.identity != identity:
            return Decision("deny", "not_authorized")
        self.identity = identity
        target = abs(nose_offset) < 0.14
        if self.stage == 1:
            target = nose_offset * (1 if self.direction == "right" else -1) > 0.23
        if not target:
            self.since = None
        elif self.stage == 3:
            if confirmed:
                return Decision("allow_demo", "matched_and_checked", identity)
        elif self.since is None:
            self.since = when
        elif when - self.since >= 0.35:
            self.stage += 1
            self.since = None
        return None


def verify_camera(engine, passive, templates, index=0):
    if not templates:
        return Decision("deny", "not_authorized")
    challenge = Challenge()
    window = "Smart Home - demo face check"
    with open_camera(index) as camera:
        try:
            deadline = monotonic() + 18
            while monotonic() < deadline:
                ok, frame = camera.read()
                if not ok or frame is None:
                    raise RuntimeError("Camera capture failed.")
                faces = engine.detect_faces(frame)
                preview = cv2.flip(frame, 1)
                cv2.putText(preview, challenge.prompts[challenge.stage], (8, 30),
                            cv2.FONT_HERSHEY_SIMPLEX, 0.6, (0, 255, 0), 2)
                cv2.imshow(window, preview)
                key = cv2.waitKey(1) & 255
                if key in (27, ord("q")):
                    return Decision("deny", "not_authorized")
                if not faces and challenge.identity is None:
                    continue
                if len(faces) != 1:
                    return Decision("inconclusive", "capture_failed")
                face = faces[0]
                try:
                    embedding = engine.extract_embedding(frame, face)
                except (ValueError, cv2.error):
                    return Decision("inconclusive", "low_confidence")
                match = recognize_face(embedding, templates)
                if match.person is None:
                    if match.status == "Unknown":
                        return Decision("deny", "unknown_face")
                    return Decision("inconclusive", "low_confidence")
                if not passive.score(frame, face) >= 0.90:
                    return Decision("deny", "liveness_failed")
                eyes = float(abs(face[6] - face[4]))
                if eyes < 8:
                    return Decision("inconclusive", "low_confidence")
                # Preview is mirrored, so increasing original x moves left on screen.
                offset = float((0.5 * (face[4] + face[6]) - face[8]) / eyes)
                decision = challenge.observe(match.person.person_id, offset, monotonic(), key == 13)
                if decision:
                    return decision
            return Decision("inconclusive", "liveness_failed")
        finally:
            cv2.destroyAllWindows()
