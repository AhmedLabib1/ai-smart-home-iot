# M1 Firebase handoff for Flutter and ESP32

## Start the local demo

Use Node 22 or 24, Firebase CLI (tested with 15.38.0), JDK 21, and Python 3.11+ for the operator tool. In PowerShell, from the repository root:

```powershell
java -version
firebase.cmd emulators:start --only "auth,database" --project demo-smart-home
```

If the demo emulator is already running, use that instance. The default database instance is `demo-smart-home-default-rtdb`. Select this name in the Emulator UI when inspecting Flutter's data. For persistent test accounts and data, add `--export-on-exit=.firebase-local-data` on first start, stop normally with Ctrl+C and add `--import=.firebase-local-data` on subsequent starts. The export contains local account data and stays private.

Open http://127.0.0.1:4000/auth to create an email/password test account for each client you need. Copy the generated UID. In another terminal:

```powershell
python -m pip install -r firebase/requirements.txt
$uid = Read-Host "Paste an existing Auth Emulator UID"
python firebase/tools/set_emulator_claims.py $uid human
```

Every approved human gets identical full control, with **no `admin`/`user` role**. The `human` assignment registers the emulator UID in `home_access/<uid>` and clears any legacy role/device claims. Keep a distinct account for each ESP32 and assign one `door`, `garage`, `lighting`, `climate`, `security` device claim. Share demo credentials privately. For Cloud, use [Role-free homeowner setup](../docs/roleless-home-access.md).

## Connect Flutter

Use firebase_core, firebase_auth and firebase_database. Initialize once before signing in or opening listeners. For local debug builds use the same demo project and explicit database namespace as the CLI and tests. Android Studio's standard Android emulator reaches the host through 10.0.2.2. On Windows desktop or a browser on the same laptop use 127.0.0.1. This loopback setup is for the laptop and its Android emulator; physical phone and firmware networking is a separate integration step.

```dart
WidgetsFlutterBinding.ensureInitialized();
final app = await Firebase.initializeApp(
  options: const FirebaseOptions(
    apiKey: 'demo-key',
    appId: '1:123456789:android:0000000000000000',
    messagingSenderId: '123456789',
    projectId: 'demo-smart-home',
    databaseURL: 'https://demo-smart-home-default-rtdb.firebaseio.com',
  ),
);
const host = '10.0.2.2'; // Use 127.0.0.1 on the laptop itself.
final auth = FirebaseAuth.instanceFor(app: app);
await auth.useAuthEmulator(host, 9099);
final db = FirebaseDatabase.instanceFor(
  app: app, databaseURL: 'https://demo-smart-home-default-rtdb.firebaseio.com',
);
db.useDatabaseEmulator(host, 9000);
await auth.signInWithEmailAndPassword(email: email, password: password);
```

Use these local options only in the emulator build. Android debug builds must allow local HTTP to the emulator address. Keep production configuration and transport policies separate.

## Paths and ownership

IDs: door, garage, lighting, climate, security. Use a separate listener for each device's telemetry. Rules are evaluated at the requested path. Subscribe at the paths below.

| RTDB path | Reader | Writer | Flutter behavior |
| --- | --- | --- | --- |
| devices/{id}/telemetry | Approved human and own device | Own device | Subscribe to onValue. Missing data means unknown. Derive staleness from last_seen_ms. |
| devices/{id}/settings | Approved human and own device | Approved human | Read or update according to the matching settings fixture. |
| devices/{id}/commands | Own device | Individual records only | ESP32 listens for child-added and checks expiry, action, physical safety and deduplication. |
| devices/{id}/commands/{cmd} | Approved human and own device | Approved human, create once | Send manual requests with requested_by equal to Firebase UID. |
| devices/{id}/acks/{cmd} | Approved human and own device | Own device, create once for existing command | Listen for completed, failed or rejected. |
| events | Approved humans | Own device creates individual records | Listen for alerts. Backend owns face_denied. |
| Cloud Storage | Denied | Denied | Face photos and embeddings stay local to M1 vision. |

## One button press through to its result

```dart
final commandRef = db.ref('devices/door/commands').push();
final id = commandRef.key!;
final now = DateTime.now().millisecondsSinceEpoch;
await commandRef.set({
  'version': '1.0', 'device_id': 'door', 'command_id': id,
  'source': 'manual', 'action': 'lock', 'requested_by': auth.currentUser!.uid,
  'created_at_ms': now, 'expires_at_ms': now + 10000, 'status': 'pending',
});
final ack = db.ref('devices/door/acks/$id').onValue;
```

Subscribe to ack with the screen's lifecycle. A null snapshot means pending. On timeout show “No confirmation”; never retry a sensitive command automatically. A denied write is a rejected request. Display actual door closure from telemetry.sensors.door_closed and estimated lock position from telemetry.reported.lock_position. A terminal ACK belongs at the matching ID; the original command stays pending and immutable. RTDB omits a null error_code, so the client should treat an absent value as null. ESP32 firmware must independently check clock, expiry, replay and local safety before actuation.

| Device | Allowed manual actions | Sensitive operation |
| --- | --- | --- |
| door | lock, unlock | All approved humans |
| garage, lighting, climate | turn_on, turn_off | Garage controls its indicator |
| security | arm, disarm, silence_alarm | All approved humans |

For integration payloads see contracts/examples/telemetry-*.json, settings-*.json, command-light-on.json, ack-light-on.json and alert-security.json. Replace fixture IDs, requested_by and timestamps at runtime. Use the fixtures as mock data for UI work, and handle an empty initial database. The shared versioned schemas are in contracts/schemas. Admin SDK writes bypass RTDB rules; the future FastAPI service must enforce policy before issuing face or assistant commands.

## Repeat acceptance checks

Start a separate QA instance in terminal A from the repository root:

```powershell
firebase.cmd emulators:start --config firebase/emulator-tests.json --only "auth,database,storage" --project demo-smart-home-qa
```

Then in terminal B:

```powershell
npm.cmd ci --prefix firebase/tests
npm.cmd --prefix firebase/tests test
npm.cmd --prefix firebase/tests run test:storage
python -m pip install -r firebase/requirements.txt
python firebase/tests/auth_flow.py
```

QA uses Auth 19099, RTDB 19000 and Storage 19199. The Node tests exercise the rules loaded by the CLI. The Storage test checks denied reads, writes and deletes for signed-out, approved, unapproved and device clients. The Python check signs in temporary accounts, verifies their ID tokens, writes a command and reads its device ACK. It removes only the accounts created by that run. The completed exchange remains in the disposable QA database until it stops. Stop the QA terminal with Ctrl+C.

## Delivery status

Local Auth and RTDB acceptance passed. The [shared online project](README.md#shared-online-project) has Email/Password and the RTDB rules deployed. The Flutter Android app reads telemetry, settings and events and sends manual commands through the matching ACK path. Physical ESP32 behavior requires tests with the boards connected. The tests in this handoff cover local access policy and data exchange.
