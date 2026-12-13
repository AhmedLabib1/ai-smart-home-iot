# Face Mobile V1 — runtime benchmark (updated for two-model mobile build)

The original M1 `services/ai/vision` Python prototype remains unchanged. The
Android Face Recognition Lab loads the same revision-pinned ONNX weights,
verified by the existing downloader and again at runtime. No Python service,
cloud inference, camera, enrollment or device commands are involved in V1.

From the repository root on Windows:

```cmd
python scripts\prepare_mobile_face_models.py
cd mobile
flutter analyze
flutter test
```

Build/run with your existing Firebase and Assistant defines. In Settings →
Home & access → Face Recognition Lab, run the CPU benchmark and copy the results.
No API token is needed for these public model files. The initial build needs
internet for model weights and the Maven dependency; subsequent inference is offline.
The root `.gitignore` already excludes `.onnx` files. Do not commit them.

## Measurement

ONNX Runtime Android 1.22.0. CPU EP, four threads; then XNNPACK EP with four
threads and regular CPU fallback with one thread, when available. Five warmups
and twenty measurements per model/configuration, sequentially. The first
warmup validates float outputs are nonempty and finite. Median, p95, mean,
session creation and process PSS are reported. XNNPACK registered does not
prove every node is delegated. Inputs are deterministic synthetic tensors at
640x640 (YuNet) and 112x112 (SFace). Earlier V1 runs also measured MiniFASNet-V2; that model is no longer packaged or measured on Android. Times are not full
camera-to-decision latency or accuracy results. No timing values are fabricated.

## Models and upstream licenses

- YuNet: `opencv/face_detection_yunet`, revision `3cc26e7f1014a5ee5d74a42acee58bafc9d0a310` (MIT).
- SFace: `opencv/face_recognition_sface`, revision `3d7082438a6e4551e840c9b2bb60b71e8da4b524` (Apache-2.0 per OpenCV Zoo).
- ONNX Runtime: MIT. https://onnxruntime.ai/docs/execution-providers/Xnnpack-ExecutionProvider.html

Before redistributing a model-bearing APK, bundle the applicable upstream license
and attribution files. This phase is for local testing only.

## Integrated mobile version

See face-mobile-v2.md. The current mobile build uses face matching only, with no
liveness or presentation-attack detection. The M1 desktop prototype is unchanged
apart from the downloader accepting an optional model list. Historical three-model
benchmark measurements do not describe current two-model camera latency.
