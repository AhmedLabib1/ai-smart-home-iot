
"""Verify local model files and explicitly download the pinned weights."""

from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path
from shutil import copyfileobj
from tempfile import NamedTemporaryFile
from urllib.request import urlopen


@dataclass(frozen=True)
class Model:
    repository: str
    revision: str
    filename: str
    checksum: str

    @property
    def url(self) -> str:
        return f"https://huggingface.co/{self.repository}/resolve/{self.revision}/{self.filename}"


YUNET = Model(
    "opencv/face_detection_yunet",
    "3cc26e7f1014a5ee5d74a42acee58bafc9d0a310",
    "face_detection_yunet_2023mar.onnx",
    "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4",
)
SFACE = Model(
    "opencv/face_recognition_sface",
    "3d7082438a6e4551e840c9b2bb60b71e8da4b524",
    "face_recognition_sface_2021dec.onnx",
    "0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79",
)


MINIFAS = Model(
    "garciafido/minifasnet-v2-anti-spoofing-onnx",
    "d29c87568ca9b5662da803b10f217c4db20b142b",
    "minifasnet_v2.onnx",
    "d7b3cd9ba8a7ceb13baa8c4720902e27ca3112eff52f926c08804af6b6eecc7b",
)


def _valid(path: Path, model: Model) -> bool:
    if not path.is_file():
        return False
    checksum = sha256()
    with path.open("rb") as source:
        for chunk in iter(lambda: source.read(1024 * 1024), b""):
            checksum.update(chunk)
    return checksum.hexdigest() == model.checksum


def model_path(directory: Path, model: Model) -> Path:
    """Return a verified local model path without using the network."""
    path = directory / model.filename
    if not _valid(path, model):
        raise ValueError(f"Missing or corrupt model: {path}. Run download-models.")
    return path


def download_models(directory: Path, models: tuple[Model, ...] = (YUNET, SFACE, MINIFAS)) -> tuple[Path, ...]:
    """Download missing weights, verify SHA-256, then publish each file atomically."""
    directory.mkdir(parents=True, exist_ok=True)
    for model in models:
        destination = directory / model.filename
        if _valid(destination, model):
            continue
        with NamedTemporaryFile(dir=directory, suffix=".part", delete=False) as temporary:
            temporary_path = Path(temporary.name)
        try:
            with urlopen(model.url, timeout=60) as source, temporary_path.open("wb") as target:
                copyfileobj(source, target)
            if not _valid(temporary_path, model):
                raise ValueError(f"Checksum mismatch for {model.filename}")
            temporary_path.replace(destination)
        finally:
            temporary_path.unlink(missing_ok=True)
    return tuple(directory / model.filename for model in models)
