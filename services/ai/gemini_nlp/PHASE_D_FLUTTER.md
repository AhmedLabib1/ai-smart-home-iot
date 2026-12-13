# Phase D — Flutter Qwen intent preview (no hardware control)

This opt-in path is only for **Firebase Cloud sign-ins**. Enter Demo continues to
use the existing mock assistant. Phase D deliberately DOES NOT write to RTDB,
submit device commands, open doors or disarm security. Qwen requests go via the
Firebase-authenticated Phase C API. **Never add the Groq API key or Firebase
Admin private key to the Flutter project or APK.**

## 1. Start the local backend securely

From `ai-smart-home-iot` repository root, stop any old Uvicorn process running
on port 8080 (`Ctrl+C` in that CMD). Then:

```cmd
"%USERPROFILE%\atrium-hosted-venv\Scripts\python.exe" -m services.ai.gemini_nlp.local_server
```

Supply your existing Firebase project/RTDB details and service account file
under `%USERPROFILE%\atrium-secrets`; paste the Groq key at the hidden prompt.
This starts on **127.0.0.1:8080 only**, not an exposed LAN interface. Use a
second terminal to verify:

```cmd
curl.exe http://127.0.0.1:8080/healthz
```

Expected: `{"status":"ok","mode":"intent_only"}`. This health check is not
an authentication test; Phase C already performed the signed-in smoke test.

## 2A. Flutter + Android emulator

From `mobile/`, with your already working **ignored** `build/firebase-cloud.json`:

```cmd
flutter pub get
flutter run -d emulator-5554 --dart-define=FIREBASE_CLOUD=true --dart-define-from-file=build/firebase-cloud.json --dart-define=ATRIUM_ASSISTANT_BASE_URL=http://10.0.2.2:8080
```

Use `flutter devices` if your emulator's ID is different. Sign in with the
approved Firebase account, open **Assistant**, and submit `ولع نور الصالة`.
Look for `Qwen understood` and `Preview only — no device command sent`.

## 2B. Flutter + real Android phone over USB (debug only)

Enable USB debugging, connect the phone to the Windows machine, verify the
phone in `flutter devices`, and forward the Android loopback port using ADB:

```cmd
"%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe" reverse tcp:8080 tcp:8080
```

Then run Flutter from `mobile/`, replacing `<PHONE_ID>` with the actual device ID:

```cmd
flutter run -d <PHONE_ID> --dart-define=FIREBASE_CLOUD=true --dart-define-from-file=build/firebase-cloud.json --dart-define=ATRIUM_ASSISTANT_BASE_URL=http://127.0.0.1:8080
```

The USB reverse tunnel reaches the loopback backend. **Do not** change the
backend bind address to `0.0.0.0` or send Firebase ID tokens over ordinary
unencrypted Wi-Fi HTTP. Local HTTP is accepted only for loopback targets in
Flutter debug builds. A signed/release APK requires an HTTPS backend.

## 3. Verify and prepare the next phase

```cmd
flutter pub get
dart format lib test
flutter analyze
flutter test test/hosted_qwen_assistant_test.dart
flutter test
```

If `ATRIUM_ASSISTANT_BASE_URL` is not supplied, the existing demo assistant is
still clearly labeled Demo; no network NLP request is attempted. In hosted
mode, failures return safe UI messages, not invented mock successes.

For a **phone-without-laptop** demo, Phase E must deploy the separate Phase C
backend behind HTTPS with encrypted server-only Groq and Firebase credentials,
then pass `--dart-define=ATRIUM_ASSISTANT_BASE_URL=https://...` at build time.
Cloud hosting, billing, distributed abuse limits, independent confirmation and
replay-safe dispatch are **not implemented** by Phase D.
