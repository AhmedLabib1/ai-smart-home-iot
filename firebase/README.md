# Firebase topology

Use **one shared demo Firebase project** for app/5 ESP32s. Use Emulator Suite or separate dev project for all developer testing.

## RTDB paths (contracts fixed once approved)
```
/devices/{device_id}/telemetry
/devices/{device_id}/settings
/devices/{device_id}/commands/{command_id}
/devices/{device_id}/acks/{command_id}
/events/{event_id}
```

- Logged-in Flutter manual commands have `source=manual`; trusted server originates AI/face commands.
- ESP32 can only write own telemetry, own ACK, own alert event; reads own commands/settings.
- Every **approved Firebase Auth human account** has the same full control: read data, change settings, send manual commands (including door unlock and security disarm). No `admin`/`user` custom-claim roles.
- Human approval is a server-managed `home_access/<uid>: true` registry (not writable by clients). Unapproved accounts cannot control a physical house, even if they sign up with Firebase Auth.
- ESP32 identity remains restricted by its own `device_id` claim to its telemetry, ACKs, settings/commands reads and event writes. Run emulator acceptance before deploying.
- Existing legacy seed data must be removed/migrated when contract version changes; do not leave two schemas in same database.
- Command v1 omits `parameters` entirely to avoid RTDB empty-object serialization ambiguity; only the AI intent schema contains a parameter object.
- FCM send requires a trusted worker/Cloud Functions trigger; decide availability and cost before deployment.

## Local implementation and acceptance

See [Flutter and ESP32 handoff](FLUTTER_HANDOFF.md) for local setup, device claims, the manual command/ACK flow and isolated emulator test commands.

## Shared online project

The team project is `atrium-smart-home-iot`. Email/Password is enabled, and the default Realtime Database in `europe-west1` uses `database.rules.json` at `https://atrium-smart-home-iot-default-rtdb.europe-west1.firebasedatabase.app`. The Android app is registered. A lighting record with `firmware_version: cloud-demo-fixture` is a sample. The Flutter app displays it with controls disabled until the lighting ESP32 reports its own telemetry.

For an empty team project, register the Android app `com.example.ai_smart_home` and create the default Realtime Database in **Locked mode**. Use a dedicated project ID and its exact regional database URL. The Flutter app targets one shared home. Use a separate project or the emulator for development.

After running the acceptance checks, deploy the RTDB rules and the Email/Password provider from the repository root. `PROJECT_ID` below is the shared project's actual ID.

```powershell
firebase deploy --only auth,database --project PROJECT_ID
```

Create or use a Firebase Authentication human account, then approve its UID using Firebase Admin SDK credentials. No human role assignment is needed. An unapproved account cannot access the home. Keep a **separate** Auth UID with a scoped `device_id` claim for each ESP32. See [Role-free homeowner setup](../docs/roleless-home-access.md).

```console
python -m pip install -r firebase/requirements.txt
python firebase/tools/authorize_home_user.py --project atrium-smart-home-iot --uid HUMAN_UID
python firebase/tools/set_cloud_claims.py --project atrium-smart-home-iot DEVICE_UID lighting
```

**Approval must precede deploying the new rules to avoid locking out existing Flutter users.** Keep Firebase Admin credentials off the app, ESP32 and Git. The roleless rules keep device-only write permissions and immutable command/ACK validation.
