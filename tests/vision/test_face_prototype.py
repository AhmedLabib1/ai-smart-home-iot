
"""Regression tests using temporary storage, synthetic vectors and mock cameras."""

from importlib.util import find_spec
from pathlib import Path
from tempfile import TemporaryDirectory
import sys
import unittest
from unittest.mock import Mock, patch

if any(find_spec(package) is None for package in ("cv2", "numpy")):
    raise unittest.SkipTest("Install services/ai/vision/requirements.txt to run the vision tests.")

import numpy as np

from services.ai.vision.camera import capture_face
from services.ai.vision.embeddings import compare_embeddings
from services.ai.vision.face_engine import FaceEngine, read_image
from services.ai.vision.model_loader import YUNET, model_path
from services.ai.vision.recognition import recognize_face, recognize_frame
from services.ai.vision.storage import FaceStore


VECTORS = np.eye(128, dtype=np.float32)


@unittest.skipUnless(sys.platform == "win32", "DPAPI requires Windows")
class StorageTests(unittest.TestCase):
    def setUp(self):
        self.directory = TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.store = FaceStore(Path(self.directory.name))

    def test_admin_user_persist_and_match(self):
        admin = self.store.enroll("ignored", VECTORS[0], admin=True, consent=True)
        user = self.store.enroll("Student One", VECTORS[1], consent=True)
        reopened = FaceStore(Path(self.directory.name))
        self.assertEqual(reopened.list_people(), (admin, user))
        self.assertEqual(recognize_face(VECTORS[1], reopened.load_templates()).person, user)
        self.assertNotIn(VECTORS[0].tobytes(), reopened.path.read_bytes())

    def test_live_reader_sees_enrollment_from_another_session(self):
        writer = FaceStore(Path(self.directory.name))
        with self.store.watch_templates() as current:
            self.assertEqual(current(), ())
            admin = writer.enroll("Admin", VECTORS[0], admin=True, consent=True)
            snapshot = current()
            self.assertEqual(snapshot[0].person, admin)
            self.assertIs(current(), snapshot)

    def test_protect_admin_and_prevent_duplicate_faces(self):
        admin = self.store.enroll("Admin", VECTORS[0], admin=True, consent=True)
        with self.assertRaisesRegex(ValueError, "already registered"):
            self.store.enroll("Admin", VECTORS[1], admin=True, consent=True)
        with self.assertRaisesRegex(ValueError, "existing enrollment"):
            self.store.enroll("Duplicate", VECTORS[0], consent=True)
        self.assertEqual(self.store.list_people(), (admin,))

    def test_reject_user_without_admin_or_consent_and_casefold_names(self):
        with self.assertRaisesRegex(ValueError, "Admin first"):
            self.store.enroll("Student", VECTORS[1], consent=True)
        self.store.enroll("Admin", VECTORS[0], admin=True, consent=True)
        with self.assertRaisesRegex(ValueError, "consent"):
            self.store.enroll("Student", VECTORS[1], consent=False)
        self.store.enroll("Student", VECTORS[1], consent=True)
        with self.assertRaisesRegex(ValueError, "name already exists"):
            self.store.enroll("sTuDeNt", VECTORS[2], consent=True)

    def test_unknown_inconclusive_and_independent_matches(self):
        self.store.enroll("Admin", VECTORS[0], admin=True, consent=True)
        self.store.enroll("Student", VECTORS[1], consent=True)
        templates = self.store.load_templates()
        self.assertEqual(recognize_face(VECTORS[0] + VECTORS[1], templates).status, "Inconclusive")
        engine = Mock()
        engine.detect_faces.return_value = (np.zeros(15), np.ones(15), np.full(15, 2))
        engine.extract_embedding.side_effect = (VECTORS[0], VECTORS[2], ValueError("Too small"))
        results = recognize_frame(engine, np.zeros((128, 128, 3), np.uint8), templates)
        self.assertEqual([result.match.status for result in results],
                         ["Matched", "Unknown", "Inconclusive"])
        self.assertEqual(results[0].match.label, "Admin")
        self.assertIsNone(results[1].match.person)


class PipelineTests(unittest.TestCase):
    def test_invalid_match_configuration_and_unusable_boxes(self):
        for threshold, margin in [(np.nan, 0.05), (0.5, np.nan)]:
            with self.assertRaises(ValueError):
                recognize_face(VECTORS[0], (), threshold, margin)
        engine = Mock()
        engine.detect_faces.return_value = (np.full(15, np.nan), np.zeros(3))
        self.assertEqual(recognize_frame(engine, None, ()), ())
        engine.extract_embedding.assert_not_called()

    def test_invalid_embeddings(self):
        for embedding in ([], [0] * 128, [np.nan] * 128, np.zeros((128, 1))):
            with self.subTest(shape=np.shape(embedding)), self.assertRaises(ValueError):
                compare_embeddings(VECTORS[0], embedding)

    def test_invalid_image_and_missing_model(self):
        with TemporaryDirectory() as directory:
            path = Path(directory) / "bad.png"
            path.write_bytes(b"not a png")
            with self.assertRaisesRegex(ValueError, "decode"):
                read_image(path)
            with self.assertRaisesRegex(ValueError, "Missing or corrupt"):
                model_path(Path(directory), YUNET)

    def test_enrollment_needs_exactly_one_face(self):
        engine = Mock()
        for count in (0, 2):
            engine.detect_faces.return_value = [None] * count
            with self.assertRaisesRegex(ValueError, "exactly one face"):
                FaceEngine.enrollment_embedding(engine, None)
        engine.extract_embedding.assert_not_called()

    @patch("services.ai.vision.camera.cv2")
    def test_camera_cancellation_and_read_error_release_the_camera(self, cv):
        camera = cv.VideoCapture.return_value
        camera.isOpened.return_value = True
        camera.read.return_value = True, np.zeros((32, 32, 3), np.uint8)
        cv.waitKey.return_value = ord("q")
        self.assertIsNone(capture_face())
        camera.release.assert_called_once()
        camera.reset_mock()
        camera.read.return_value = False, None
        with self.assertRaisesRegex(RuntimeError, "stopped"):
            capture_face()
        camera.release.assert_called_once()

    @patch("services.ai.vision.camera.cv2.VideoCapture")
    def test_camera_unavailable(self, factory):
        factory.return_value.isOpened.return_value = False
        with self.assertRaisesRegex(RuntimeError, "Cannot open camera"):
            capture_face()
        factory.return_value.release.assert_called_once()
