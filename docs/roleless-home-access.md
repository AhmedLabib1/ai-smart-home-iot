# Atrium: role-free homeowner access (Firebase Cloud)

**Outcome**: no `admin`/`user` permissions. Every **approved human Firebase Authentication account** can control all smart-home devices, save settings, including Living/Outdoor shared Manual/Automatic, and send valid manual door unlock/security disarm commands. ESP32 devices keep *separate*, narrowly scoped `device_id` identities. Firmware enforces its own physical safety checks.

## Why an approval list still exists

Email/Password Firebase Auth may permit someone to create an account through its API even if the Flutter app has no Sign Up button. Allowing **every** new Firebase account to unlock a real door would be unsafe. We keep a simple membership list, not a role system: `/home_access/{uid}: true` is writable only by a trusted operator/Admin SDK, never by a Flutter account or ESP32. Approved human UIDs are all equal. Unapproved users can sign in to Firebase Auth but the app rejects their home access.

## Migration and deployment (existing Cloud project)

1. Keep a backup of the current Firebase Database Rules, and do not upload any Admin JSON/private key to Git.
2. In Firebase Console → **Authentication → Users**, locate the existing human account's UID (not the ESP32 account). With your local **`GOOGLE_APPLICATION_CREDENTIALS`** pointing to the Admin SDK service account file outside the repository, run **from repo root**:

   ```cmd
   python -m pip install -r firebase/requirements.txt
   python firebase/tools/authorize_home_user.py --project atrium-smart-home-iot --uid YOUR_HUMAN_UID
   ```

   This command uses Admin SDK to add `home_access/YOUR_HUMAN_UID = true` in Realtime Database without giving a role; it works before or after the new rules are deployed. For any additional human account, repeat with its UID. Alternative: `--email "person@example.test"` instead of `--uid`.
3. Test rules in isolated Emulator before touching cloud:

   ```cmd
   firebase emulators:start --config firebase/emulator-tests.json --only auth,database,storage --project demo-smart-home-qa
   ```

   In a second CMD window:

   ```cmd
   npm.cmd ci --prefix firebase/tests
   npm.cmd --prefix firebase/tests test
   npm.cmd --prefix firebase/tests run test:storage
   ```

4. Once approved and tested, deploy **database rules only**:

   ```cmd
   firebase deploy --only database --project atrium-smart-home-iot
   ```

   This changes the **Cloud access policy**, not any ESP32 firmware or existing telemetry data.
5. Build and install the updated **Firebase Cloud** Flutter APK. The existing build config should be preserved; use the same `--dart-define=FIREBASE_CLOUD=true` and `--dart-define-from-file=build/firebase-cloud.json` values as the prior live Firebase app (do **not** build the plain offline demo APK):

   ```cmd
   cd mobile
   flutter analyze
   flutter test
   flutter build apk --debug --dart-define=FIREBASE_CLOUD=true --dart-define-from-file=build/firebase-cloud.json
   ```

   Check that the local `build/firebase-cloud.json` is available and ignored from Git. The APK appears at `build/app/outputs/flutter-apk/app-debug.apk`.
6. In Flutter Lighting, choose **Manual**: both auto fields should become `false`. Test the separate Living/Outdoor LED switches. Choose **Automatic**: both fields should become `true`, and both LDRs control their individual LEDs.

## Revocation or troubleshooting

- Revoke a human account with `python firebase/tools/authorize_home_user.py --project atrium-smart-home-iot --uid UID --revoke`. The server rules will then reject new client reads and writes for that account.
- A Firebase Auth account without `home_access/{uid}: true` sees an approval error at sign-in. A device account with `device_id` is **never** a homeowner even if added to the registry.
- Existing legacy `role: admin|user` claims are ignored by the new rules. Device claims must **not** be removed from ESP32 accounts. Use `set_cloud_claims.py` only for device identities or clearing legacy claims, never to grant a human role.
- **The Access/Authorized People UI** is a separate local face-enrollment demo, not Firebase account roles.
- Do **not** use this student hardware demo as a real-world door security system.
