"""Prepare the existing pinned M1 ONNX weights as Android build assets."""
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from services.ai.vision.model_loader import SFACE, YUNET, download_models, model_path

ASSETS = ROOT / "mobile" / "android" / "app" / "src" / "main" / "assets" / "atrium_face_models"


def main() -> None:
    print("Preparing pinned M1 FP32 weights for Android (about 39 MB).", flush=True)
    models = (YUNET, SFACE)
    download_models(ASSETS, models)
    for model in models:
        path = model_path(ASSETS, model)
        print(f"VERIFIED {path.name}: {path.stat().st_size:,} bytes", flush=True)
    (ASSETS / "minifasnet_v2.onnx").unlink(missing_ok=True)
    print("Both Android model assets are ready. Rebuild the app.", flush=True)


if __name__ == "__main__":
    main()
