# Security and biometric privacy decisions — requires emulator review

## Principles
- Flutter client uses Firebase Authentication to get ID token. FastAPI must verify token server-side with Firebase Admin; never trust a user ID sent in request body.
- There are no privileged human roles. A trusted server/operator approves each human UID in `home_access/<uid>: true`; every approved account has equal control over device settings and manual commands. Anonymous, unapproved and device accounts cannot use homeowner privileges. Device-specific accounts retain a server-set `device_id: door|garage|lighting|climate|security` claim. Tokens may need refresh after claim changes.
- Never embed Firebase Admin service-account keys in ESP32, Flutter, or git. Demo ESP32 credentials are individually provisioned, scoped to a single device and stored outside tracked source (NVS/local secrets); treat exposure as revocation event.
- Manual Flutter commands are limited by Firebase RTDB rules (`source=manual`); face/assistant-origin commands are written only from the trusted service and cannot be forged by a user.
- Firmware still validates action, expiry, dedupe and physical safety before touching actuator. Validation layers are intentionally redundant.
- Face images require explicit consent from volunteers. Capture only for enrollment/verification; delete source enrollment photos once templates are created unless explicit short retention agreed. Protect embeddings, authorize access and delete on revoke.
- Denials and notifications store only event code/time/device, **no raw face photographs**. Do not claim protection from photos/videos without tested liveness / anti-spoofing controls.
- Prototype door only. Do not use this student demo as a real physical-access control device.

## Unverified implementation gates
1. Run `firebase/database.rules.json` against Emulator Suite with signed-out/approved/unapproved/dedicated-device tokens (positive and negative tests).
2. Include a test proving client cannot create `source=face` or mutate an existing command or ACK.
3. Include a test proving device A cannot write telemetry or ACK for device B; app cannot forge sensor readings.
4. Verify direct Firebase Admin SDK writes bypass rules intentionally and remain constrained by FastAPI's application policy.
5. Validate service-account key handling in CI and laptops; no copies in PRs.
6. Define a private storage mechanism and HTTPS path for Flutter face enrollment; keep user biometrics out of fixtures.

`firebase/database.rules.json` is a REVIEW DRAFT, **not verified for deployment**. Do not deploy it until the emulator suite passes. `firebase/storage.rules` is intentionally deny-all while biometric storage path is undecided.
