
"""Runtime defaults for the local face prototype."""

import os
from pathlib import Path

MODEL_DIRECTORY = Path(__file__).resolve().parents[1] / "models"
DATA_DIRECTORY = Path(os.environ.get("LOCALAPPDATA", Path.home())) / "SmartHomeFaceVision"
DETECTION_THRESHOLD = 0.9
MATCH_THRESHOLD = 0.5
DUPLICATE_THRESHOLD = 0.5
MATCH_MARGIN = 0.05
MINIMUM_FACE_SIZE = 64
