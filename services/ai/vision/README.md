
# Local face recognition prototype

This M1 module reorganizes the original YuNet/SFace notebook into reusable Python code. The cleaned notebook calls the same modules as the CLI. It demonstrates consented enrollment and face matching on a Windows laptop.

```mermaid
flowchart LR
  A[Local webcam or image] --> B[YuNet face detection]
  B --> C[Quality screening and SFace alignment]
  C --> D[SFace embedding]
  D --> E[Cosine match per face]
  F[(Local DPAPI-protected templates)] --> E
  E --> G[Notebook or CLI display]
```

| Module | Responsibility |
| --- | --- |
| `config.py` and `model_loader.py` | Runtime defaults, pinned downloads and offline checksum verification |
| `face_engine.py` and `embeddings.py` | Image decoding, YuNet, alignment, SFace and validated cosine similarity |
| `storage.py` | One primary Admin, participant enrollment, duplicate checks and protected persistence |
| `recognition.py` | Independent results for each detected face |
| `camera.py` and `cli.py` | Explicit camera capture, display and local commands |
| `notebooks/face_recognition_demo.ipynb` | Guided use of the reusable modules |

## Windows setup

Run in CMD from the repository root.

```cmd
python -m venv .venv
.venv\Scripts\activate.bat
python -m pip install -r services\ai\vision\requirements.txt -r tests\requirements.txt
python -m services.ai.vision.cli download-models
python -m unittest discover -s tests -v
```

The download command stores models in the Git-ignored `services/ai/models` directory. Runtime commands work offline after installation and model setup. Use `--models "C:\path\to\models"` before the command to choose another directory.

| Model | Pinned Hugging Face repository | License | Input and output |
| --- | --- | --- | --- |
| YuNet | [opencv/face_detection_yunet](https://huggingface.co/opencv/face_detection_yunet/tree/3cc26e7f1014a5ee5d74a42acee58bafc9d0a310) | MIT | BGR uint8 image via OpenCV. Each result contains a bounding box, five landmarks and a confidence score. |
| SFace | [opencv/face_recognition_sface](https://huggingface.co/opencv/face_recognition_sface/tree/3d7082438a6e4551e840c9b2bb60b71e8da4b524) | Apache-2.0 | Aligned 112 × 112 BGR face via OpenCV. The model returns a 128-feature embedding. |

`model_loader.py` pins the full SHA-256 hashes checked during downloads and model loading. Both models run through OpenCV on the CPU. The pinned models are candidates for team review.

## Run the prototype

```cmd
python -m services.ai.vision.cli --help
python -m services.ai.vision.cli enroll-admin --consent
python -m services.ai.vision.cli enroll-user "Consenting Participant" --consent
python -m services.ai.vision.cli enroll-user "Another Participant" --consent --image "C:\path\to\consented-photo.jpg"
python -m services.ai.vision.cli list-users
python -m services.ai.vision.cli recognize-image "C:\path\to\consented-test.jpg"
python -m services.ai.vision.cli webcam --consent
```

Press Space to capture during enrollment. Press Q to cancel capture or exit the live display. If the default camera is unavailable, try placing `--camera 1` before the command.

For Jupyter, run `python -m pip install notebook` and then `python -m notebook services/ai/vision/notebooks/face_recognition_demo.ipynb`. Camera and enrollment examples require an explicit opt-in or uncommenting. Clear all notebook outputs before saving the tracked copy.

## Data and behavior

The store creates `%LOCALAPPDATA%\SmartHomeFaceVision\face_vision.sqlite3`. Windows DPAPI encrypts each embedding for the current Windows user. SQLite stores display names, roles, IDs and timestamps as readable metadata. Anyone running as the same Windows user can use that account's local store. The existing `~/.smart_home_face_demo` data stays in the original location. To use the new store, explicitly re-enroll participants. Source frames stay in memory unless the operator supplies an existing image.

The experimental defaults are 0.9 detection confidence, 0.5 cosine similarity, 0.5 duplicate similarity, and a 0.05 margin between the best two identities. Cosine similarity measures vector alignment. Duplicate and quality checks can reject legitimate samples. Lighting, blur, distance and pose affect both detection and matching. Image enrollment provides no evidence of physical presence.

The CLI labels faces and retains one template per participant. The [M1 FastAPI service](../README.md) provides a separate admin-managed store, revocation and interactive verification for a demo door.

The service also loads a pinned MiniFASNet-V2 ONNX export (Apache-2.0, original weights by Minivision). The exported graph emits logits. The preprocessing and class order follow the original inference code: a 2.7x face crop, 80x80 float BGR input on the original pixel scale, softmax class 1 for live. The demo threshold is 0.90. Recognition and presentation-attack error rates on the target population remain unmeasured. [Pinned weights](https://huggingface.co/garciafido/minifasnet-v2-anti-spoofing-onnx/tree/d29c87568ca9b5662da803b10f217c4db20b142b) · [Upstream class interpretation](https://github.com/minivision-ai/Silent-Face-Anti-Spoofing/blob/master/test.py) · [Upstream tensor conversion](https://github.com/minivision-ai/Silent-Face-Anti-Spoofing/blob/master/src/data_io/functional.py)

## Manual check on the laptop

1. Enroll the consenting Admin, close the process, and check that `list-users` shows the same ID.
2. Try Q during capture. Confirm the webcam closes and the participant list stays the same.
3. Try a blank frame, two people in one frame, and a dim or blurred single face. Confirm each enrollment is rejected.
4. Try to enroll the Admin again under another name. Confirm the duplicate check rejects it. Register a different consenting participant and confirm the list remains readable.
5. Start the webcam mode with a consenting enrolled and an unenrolled participant. Check both labels independently and disconnect or close the camera to check cleanup.
