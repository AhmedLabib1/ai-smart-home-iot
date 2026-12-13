<div align="center">

# Atrium

**AI-Powered Smart Home IoT**

A connected smart-home prototype with five physical subsystems, one ESP32 hub, a Flutter mobile application, natural-language control, and on-device face recognition.

![Flutter](https://img.shields.io/badge/Flutter-Android-02569B?logo=flutter&logoColor=white)
![ESP32](https://img.shields.io/badge/ESP32-IoT%20Hub-E7352C?logo=espressif&logoColor=white)
![Firebase](https://img.shields.io/badge/Firebase-Auth%20%26%20RTDB-FFCA28?logo=firebase&logoColor=black)
![FastAPI](https://img.shields.io/badge/FastAPI-Vercel-009688?logo=fastapi&logoColor=white)
![ONNX Runtime](https://img.shields.io/badge/ONNX%20Runtime-On--Device%20AI-6B7280)

[Mobile App](#mobile-application) · [Features](#smart-home-features) · [Architecture](#system-architecture) · [Setup](#getting-started) · [Testing](#testing-and-validation)

</div>

## Overview

Atrium integrates embedded hardware, cloud connectivity and AI into a single smart-home experience. An Android phone can monitor the home, control actuators, adjust automation settings, and interact with an AI assistant through typed or spoken commands. Door unlocking in the mobile demo is protected by a local face-matching workflow.

The five physical subsystems share **one ESP32**. Firebase Realtime Database synchronizes readings, settings, commands and acknowledgments between the hub and authorized app users. The assistant uses a hosted Qwen model, while face detection and recognition execute directly on the phone. Normal operation of the connected demonstration does not require a running laptop; the phone and ESP32 need internet access and the cloud services must be available.

> **Scope:** University demonstration prototype, not a production home-security or access-control system.

## Mobile Application

The Flutter application brings real-time monitoring, manual controls, automation, alerts and AI interactions into a consistent interface with light and dark themes.

<table>
  <tr>
    <th width="33%">Home Dashboard</th>
    <th width="33%">Smart Door</th>
    <th width="33%">Dual-Zone Lighting</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/screens/dashboard.jpg" width="240" alt="Atrium dashboard with device cards and connection states" /></td>
    <td align="center"><img src="docs/screens/smart-door.jpg" width="240" alt="Smart door controls and auto-lock settings" /></td>
    <td align="center"><img src="docs/screens/lighting.jpg" width="240" alt="Living room and outdoor lighting controls" /></td>
  </tr>
  <tr>
    <th>AI Assistant</th>
    <th>Face Enrollment</th>
    <th>Camera Enrollment UI</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/screens/ai-assistant.jpg" width="240" alt="Qwen assistant with device command acknowledgments" /></td>
    <td align="center"><img src="docs/screens/face-enrollment.jpg" width="240" alt="Local face enrollment and profile management" /></td>
    <td align="center"><img src="docs/screens/face-camera-composite.png" width="240" alt="Illustrative composite of the redesigned face enrollment camera interface" /></td>
  </tr>
</table>

*Application captures from different demonstration states. The final camera image is an illustrative composite of the enrollment interface, not an unedited recognition-test capture. Connection indicators reflect the state at capture time.*

## Smart Home Features

| Module | Hardware | Capabilities |
| --- | --- | --- |
| **Smart Door** | Servo motor | Lock/unlock, adjustable automatic re-lock timer, local face authorization in the demo app; estimated servo position |
| **Smart Garage** | Ultrasonic sensor, LED | Parking occupancy and distance monitoring; automatic parking indicator or manual LED control |
| **Smart Lighting** | LEDs, two LDR sensors | Independent Living and Outdoor LED controls, shared Manual/Automatic mode and adjustable light thresholds |
| **Climate Control** | DHT11, fan and driver | Temperature/humidity monitoring, fan controls, automatic temperature thresholds with hysteresis, session charts |
| **Security System** | PIR sensor, buzzer | Arm/disarm, motion alerts, silence alarm and a locally enforced five-second buzzer limit |

Additional app capabilities include device connection monitoring, live settings updates, Firebase sign-in, command feedback, activity/alert views and theme preferences. The garage indicator is not a motorized garage door. Door position is inferred from the last completed servo command, not measured by a physical position sensor.

## System Architecture

```mermaid
flowchart TD
    U[User] --> M[Flutter Android App]
    M <-->|Sign-in and ID token| A[Firebase Authentication]
    M <-->|Telemetry, settings, commands, ACKs and events| R[(Firebase Realtime Database)]
    M -->|Text and Firebase ID token over HTTPS| V[FastAPI on Vercel]
    V -->|Verify identity and home approval| A
    V -->|Read approved home context| R
    V <-->|Intent inference| Q[Qwen via Groq]
    V -->|Validated intent only| M
    subgraph Phone[On-device face recognition]
        C[Front camera / CameraX] --> Y[YuNet face detector]
        Y --> S[SFace embeddings]
        S <-->|Local matching| F[(Encrypted local templates)]
    end
    M -->|Enrollment or unlock authorization| C
    S -->|Match or deny| M
    R <-->|Wi-Fi / HTTPS| E[Single ESP32 hub]
    E <--> H[Door / Garage / Lighting / Climate / Security]
```

### Device command lifecycle

1. An approved user chooses an action through the Flutter UI or the assistant.
2. The app validates the action and checks device availability, mode and applicable authorization. In the demo, door unlock additionally requires a local face match.
3. The app creates a short-lived command in Firebase. The ESP32 checks its validity, expiry, and previous acknowledgment before acting.
4. The hub executes the allowed operation and publishes an acknowledgment (ACK) linked to the command ID.
5. Flutter displays the result together with the latest reported telemetry. A timeout or missing acknowledgment is not presented as success.

The firmware runs local sensor/actuator logic alongside a background cloud task, so local automation does not require a live assistant request.

### Firebase data layout

```text
home_access/{uid}
devices/{device_id}/telemetry
devices/{device_id}/settings
devices/{device_id}/commands/{command_id}
devices/{device_id}/acks/{command_id}
events/{event_id}
```

The five device IDs are `door`, `garage`, `lighting`, `climate` and `security`. See the [data contracts](contracts/README.md) and [database rules](firebase/database.rules.json) for schemas and authorization policies.

## AI Assistant

The assistant accepts English and Arabic text and Android speech recognition input. The deployed backend uses **Qwen through Groq** (`qwen/qwen3.8-27b` in the deployment snapshot) to propose a structured intent.

The FastAPI service on Vercel verifies the Firebase ID token and the user's home approval, validates the intent and returns it to Flutter. It is **intent-only**: it does not directly actuate hardware. Flutter dispatches allowed commands through the same Firebase command/ACK path as manual controls. Direct execution is a debug-demo feature; door unlock still invokes the local face workflow.

| Example command | Intended action |
| --- | --- |
| `Turn on the living room lights` | Enable the living room LED in Manual mode |
| `Turn off the fan` | Turn off the climate fan in Manual mode |
| `Open the door` | Request face authorization before unlocking the model door |
| `Arm the security system` | Enable motion monitoring when the PIR is ready |

The hosted assistant requires internet access and available Groq/Vercel services. Android speech recognition availability and network requirements depend on the device's recognition service.

Backend source: [Vercel deployment snapshot](services/ai/vercel-qwen/README.md). Earlier local NLP and hosted-provider experiments are retained separately in `services/ai/` for development history.

## On-Device Face Recognition

| Component | Role |
| --- | --- |
| YuNet | Face detection and five-point facial landmarks |
| SFace | 128-dimensional face embeddings and cosine-similarity matching |
| CameraX | Native Android front-camera capture |
| ONNX Runtime Android | Local CPU inference with XNNPACK acceleration where selected |
| Android Keystore | Protection of encrypted, account-scoped local face templates |

Enrollment is initiated with consent from the app. The redesigned camera interface guides face positioning and captures automatically after acceptable frames. Users can manage up to 20 local face profiles per account and phone. Selecting **Unlock** on the Smart Door screen, including the assistant's supported unlock flow, opens the camera for verification before dispatching the model-door command.

Face images and embeddings are processed locally and are not uploaded to Firebase or the assistant backend by the application. The model assets are prepared once at build time and bundled in the APK; no model API or laptop inference service is needed at runtime.

**Important:** This version has no liveness or anti-spoof detection. Photos or screens may match. Face matching is a client-side demo gate, not a cloud-enforced biometric authorization policy. Approved Firebase users have the underlying manual command permission. Screenshots and screen recording are permitted in the redesigned camera UI, so capture or publish face imagery only with informed consent. Never use this implementation on a real entrance.

## Technology Stack

| Layer | Technologies |
| --- | --- |
| Mobile | Flutter, Dart, native Kotlin, CameraX |
| Embedded | ESP32, Arduino C++, FreeRTOS, ArduinoJson, sensor/actuator libraries |
| Cloud | Firebase Authentication, Realtime Database, Firebase Security Rules |
| AI backend | Python, FastAPI, Vercel, Groq-hosted Qwen |
| Local vision | YuNet, SFace, ONNX Runtime, CPU/XNNPACK |
| Verification | Flutter tests, Firebase Emulator Suite, Python unit tests, Kotlin face-math tests |

## Repository Structure

```text
ai-smart-home-iot/
|-- contracts/                      # Shared schemas, examples and action matrix
|-- docs/                           # Architecture, integration notes and screenshots
|   `-- screens/                    # Mobile UI gallery
|-- firebase/                       # Rules, setup tools and emulator tests
|-- firmware/                       # Embedded subsystem and unified ESP32 code
|   `-- Atrium_Firebase_Lighting_Phase1/  # Integrated five-module hub sketch
|-- mobile/                         # Flutter Android app and native camera implementation
|-- scripts/                        # Model preparation utilities
|-- services/ai/
|   |-- gemini_nlp/                 # Hosted NLP development and tests
|   |-- nlp/                        # Earlier local NLP experiment
|   |-- vercel-qwen/                # Deployable intent-only backend snapshot
|   `-- vision/                     # Earlier local vision prototype and model loader
`-- tests/                          # Shared contracts and face-math tests
```

The integrated sketch retains its original Phase 1 folder name for compatibility. Some linked subsystem and architecture documents describe earlier project phases; the architecture and runtime flow above describe the current connected demo.

## Getting Started

### 1. Prerequisites

- Flutter SDK with Dart 3.12.2 or later, Android SDK and an Android device.
- Python 3 for model preparation; Python 3.11+ is recommended for backend and Firebase tooling.
- Arduino IDE with ESP32 board support and the ESP32Servo, DHT sensor library, Adafruit Unified Sensor and ArduinoJson v7 libraries.
- An authorized Firebase project and accounts, working Wi-Fi, and a deployed assistant backend if AI control is required.

### 2. Prepare the mobile app

Clone the repository and switch to the branch containing the integrated demo, if it has not yet been merged into the default branch. Run from the repository root:

```cmd
git clone https://github.com/AhmedLabib1/ai-smart-home-iot.git
cd ai-smart-home-iot
python scripts\prepare_mobile_face_models.py
cd mobile
flutter pub get
```

The preparation script downloads the pinned YuNet and SFace ONNX assets and verifies their checksums. Model weights are excluded from Git. Allow sufficient disk space for Android builds. Review the model licenses and include required attributions before redistributing model-bearing APKs.

### 3. Configure Firebase

Register the Android app (`com.example.ai_smart_home`), enable Email/Password authentication and configure Realtime Database with the project's rules. A human account must be approved in `home_access/{uid}`; a separate ESP32 identity has device-scoped claims. Do not use a service-account key in Flutter or firmware.

Store a local `firebase-cloud.json` **outside the repository and Flutter `build/` directory**, for example under `%USERPROFILE%\atrium-secrets\`. Fill in the SDK client configuration using the registered app's `google-services.json` and the project's actual regional RTDB URL:

```json
{
  "FIREBASE_PROJECT_ID": "YOUR_PROJECT_ID",
  "FIREBASE_APP_ID": "YOUR_ANDROID_APP_ID",
  "FIREBASE_API_KEY": "YOUR_ANDROID_CLIENT_API_KEY",
  "FIREBASE_MESSAGING_SENDER_ID": "YOUR_PROJECT_NUMBER",
  "FIREBASE_DATABASE_URL": "https://YOUR_DATABASE_URL"
}
```

Follow the [Firebase setup notes](firebase/README.md), [home approval guide](docs/roleless-home-access.md) and hub setup notes below. Test rules using isolated emulators before changing a live project. Keep all actual passwords and admin credentials private.

### 4. Configure and flash the ESP32 hub

Open [`Atrium_Firebase_Lighting_Phase1.ino`](firmware/Atrium_Firebase_Lighting_Phase1/Atrium_Firebase_Lighting_Phase1.ino) in Arduino IDE. Copy the provided `secrets.example.h` to a local, ignored `secrets.h` beside the sketch; fill in the 2.4 GHz Wi-Fi and dedicated Firebase device credentials. Verify that this file is ignored before saving credentials. Use the actual ESP32 board and serial port, verify the sketch and upload it.

The single hub retains `device_id=lighting` with the scoped `hub_garage`, `hub_climate`, `hub_door` and `hub_security` claims. The integration tools and phase notes describe how to grant these capabilities without replacing the existing device identity:

[Garage](docs/garage-phase3-cloud.md) · [Climate](docs/climate-phase4-cloud.md) · [Door](docs/door-phase5-cloud.md) · [Auto-lock](docs/door-autolock-phase6.1.md) · [Security](docs/security-phase6-cloud.md)

Use appropriate motor/servo drivers, power supplies and level shifting; do not apply a 5 V ultrasonic ECHO signal directly to an ESP32 GPIO. Power the hub independently for a laptop-free demonstration.

### 5. Deploy the assistant backend (if setting up a new deployment)

Deploy only [`services/ai/vercel-qwen/`](services/ai/vercel-qwen/) as the Vercel FastAPI project. Set these server-side environment variables privately:

| Variable | Purpose |
| --- | --- |
| `FIREBASE_PROJECT_ID` | Firebase project identity |
| `FIREBASE_DATABASE_URL` | Realtime Database endpoint |
| `FIREBASE_SERVICE_ACCOUNT_JSON` | Server-only service-account JSON document |
| `GROQ_API_KEY` | Server-only Groq credential |

Use the team's existing HTTPS deployment for the shared demo, or substitute your own deployment URL in the build command. `GET /healthz` is a public availability check; `POST /v1/assistant/interpret` requires an approved Firebase ID token. A successful health check alone does not prove that Firebase or Groq is operational.

### 6. Run or build the Android demonstration

From `mobile/`, connect the phone and verify it with `flutter devices`. For the university demonstration, use the following Windows CMD command (adjust the config path and backend URL for your own deployment):

```cmd
flutter run --dart-define=FIREBASE_CLOUD=true --dart-define-from-file="%USERPROFILE%\atrium-secrets\firebase-cloud.json" --dart-define=ATRIUM_ASSISTANT_BASE_URL=https://atrium-qwen-api.vercel.app --dart-define=ATRIUM_ASSISTANT_EXECUTION=true --dart-define=ATRIUM_ASSISTANT_DIRECT_DEMO=true --dart-define=ATRIUM_FACE_DEMO_UNLOCK=true
```

Build a standalone debug APK with the same settings:

```cmd
flutter build apk --debug --dart-define=FIREBASE_CLOUD=true --dart-define-from-file="%USERPROFILE%\atrium-secrets\firebase-cloud.json" --dart-define=ATRIUM_ASSISTANT_BASE_URL=https://atrium-qwen-api.vercel.app --dart-define=ATRIUM_ASSISTANT_EXECUTION=true --dart-define=ATRIUM_ASSISTANT_DIRECT_DEMO=true --dart-define=ATRIUM_FACE_DEMO_UNLOCK=true
```

APK output: `mobile/build/app/outputs/flutter-apk/app-debug.apk`.

The `--debug` build is intentional because the direct-execution and face-unlock demo flags are debug-only. Install it on the phone, sign in with an approved account, grant camera/microphone permissions when requested, and enroll a consenting person before attempting face unlock. Face enrollment is local to each phone/account. To try the UI without cloud hardware, run `flutter run` without the Firebase cloud defines and use the simulator mode.

## Testing and Validation

| Validation | Recorded result / scope |
| --- | --- |
| Flutter automated tests | 124/124 passed after the final camera UI redesign |
| ESP32 integration | All five physical modules reported working in the team demonstration |
| Mobile controls | Command acknowledgments and updated telemetry observed during integration testing |
| AI and face workflows | Text, voice and local face authorization reported working during integration |
| Android packaging | The final cloud-enabled debug APK was built and installed successfully |

These are development and demo observations, not a security certification or a measured recognition-accuracy result. Rebuild and repeat the device acceptance tests on the final source revision, including the redesigned camera screen and an independent-power, laptop-free demo.

Run the mobile tests from `mobile/`:

```cmd
flutter analyze
flutter test
```

Run the shared Python contract tests from the repository root:

```cmd
python -m pip install -r tests/requirements.txt
python -m unittest discover -s tests -v
```

For Firebase integration checks, start the isolated Auth/Database/Storage emulator suite as described in the [Firebase handoff](firebase/FLUTTER_HANDOFF.md) and run `npm.cmd --prefix firebase/tests test` and `npm.cmd --prefix firebase/tests run test:storage` after installing its dependencies.

## Security, Privacy and Limitations

- Approved human Firebase accounts have home access; the device identity is separate and restricted to its authorized paths.
- The backend verifies identity and approval before interpreting commands; it is not a trusted biometric or actuation service.
- Commands expire and device ACKs are correlated by ID. Connection freshness and failures must be respected.
- Never commit `secrets.h`, service-account JSON, Groq keys, Wi-Fi passwords, private face templates, raw enrollment captures, model caches or build outputs. Keep shared demonstration screenshots free of credentials and obtain consent for recognizable faces and profile names.
- Door position is estimated; there is no physical closure sensor. Face matching does not include liveness or anti-spoofing. The security buzzer is a demonstration, not a certified alarm.
- Cloud features require connectivity and service availability. A single ESP32 is also a common hardware failure point.

## Team Contributions

Six-member university team, with five physical subsystems. The original work allocation covers door/Firebase and face integration (M1), garage/mobile and assistant integration (M2), lighting (M3), climate (M4), security (M5), and monitoring, testing and documentation coordination (M6). See the [original ownership plan](docs/01-scope-and-ownership.md) for the planned scope; individual commit history records actual contributions.

---

<div align="center">

**Atrium — connected hardware, intelligent control, one home.**

</div>
