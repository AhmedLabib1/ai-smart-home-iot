# Mobile face recognition V2 — integrated university demonstration

V2 keeps the V1 benchmark and M1 Python implementation. It adds the front-camera
capture, native Android ONNX inference, local face enrollment and revocation,
and an opt-in miniature-door command path. The mobile version now omits all
liveness and presentation-attack detection; M1 desktop prototype is separate. It does not
change the Qwen assistant, Vercel backend, firmware or Firebase rules.

## Build and use

Prepare the two pinned weights using `python scripts\prepare_mobile_face_models.py`
if not already done. CameraX 1.4.2 and ONNX Runtime Android 1.22.0 are pinned;
Gradle needs network access for the first build. Run `flutter analyze` and
`flutter test` in `mobile`, then use the existing Firebase/Assistant defines.
Add `--dart-define=ATRIUM_FACE_DEMO_UNLOCK=true` to **debug runs only**.
The connected Smart Door Unlock button and the Assistant's door-unlock intent
(text or voice) then request a fresh local face match. Without the define
(or in release/profile), these connected unlock entry points fail closed.
Lock and other device controls are unchanged. No server or laptop is needed for face inference.

In the signed-in Android app, go to Settings > Authorized people or Devices >
Smart Door > Face recognition. Enroll a consenting adult, using a demo alias,
then follow the camera prompts. This screen is for enrollment/revocation only.
To verify and unlock the miniature door, use Unlock on the Smart Door screen.
The app stores one
normalized 128-element template per person, up to 20 per signed-in Firebase
project/account on this device. There is no synchronization across phones.
Delete or revoke profiles from that screen. Raw camera frames are not retained;
Android Keystore AES-GCM encrypts the private no-backup template file. No face
images, templates, or match decisions are uploaded to Firebase or Vercel.

## Pipeline and limits

YuNet uses 640x640 letterboxing, BGR FP32 and OpenCV-style stride decoding/NMS.
SFace uses five-landmark similarity alignment, RGB FP32 112x112 and normalized
128-dimensional embeddings. Quality and match gates follow M1's experimental
settings (detection 0.90, minimum 64px face, grayscale mean 35–220, Laplacian
variance 20, cosine 0.50, top-two margin 0.05). Three consistent frames over
at least 350 ms debounce capture; there is no head-turn challenge, liveness
model or proof of physical presence. A photo or screen can match the enrolled
face. All thresholds are experimental and false-accept rates remain unmeasured.

Provider choice follows the S24 Ultra V1 measurements: YuNet uses XNNPACK
with CPU fallback; SFace uses CPU. Four threads as in V1. End-to-end
camera latency and concurrent memory remain to be measured on-device.

## Authorization boundary

Enrollment is local and cannot create a Firebase user or grant server access.
The signed-in Firebase user must already be permitted to send `unlock`; the app
rechecks current account, route, lifecycle, freshness, score and device
availability. The shared debug-only authorization path re-reads the local vault
before sending the existing manual command once. Both connected UI paths check
the exact ACK and matching fresh telemetry. There is no trusted server-side face
authorization; a different client could still use the existing Firebase permissions.
This is a miniature servo-door demo, not a trusted biometric access system. A
modified client can fabricate local results; no new Firebase trust is claimed.
A physical door needs independent trusted authentication, protected enrollment,
calibrated liveness and hardware sensing; servo position is not physical proof.

## Acceptance checks on the phone

- Enroll a consenting adult, close/reopen the app and verify the saved identity.
- On the miniature model only, try Unlock with an unenrolled person, two faces
  or no face. No unlock should send. Photos/screens of enrolled people may
  match; this is a known limitation, not a secure unlock mechanism.
- Cancel, background the app and deny camera permission: no command should send.
- Revoke the enrolled face, retry: no match. Re-enroll for the next test.
- Tap Unlock with the debug flag and a consenting enrolled person; check that
  authorization happens first, then one ACK and fresh telemetry. Repeat with
  Assistant text and voice. Offline/disallowed devices cannot send. Without the
  flag, connected unlock is blocked. Do not enable the flag for a real entrance.
- Test the existing Assistant, manual device controls, and V1 benchmark again.

Standalone numeric tests: compile FaceMath.kt and tests/mobile_face_math/FaceMathTest.kt
with kotlinc and run the resulting jar. The Flutter tests exercise the pure
command gate. Native camera and model-output behavior still require Android QA.
See face-mobile-v1.md for model provenance. Bundle applicable model and dependency
licenses before distributing a model-bearing APK.
