# Firebase topology — PROPOSED, not yet deployed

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
- Admin controls settings. User role defaults to read + safe manual controls; door unlock/security disarm require admin.
- The proposed rules require **Firebase custom claims** and must be tested in emulator first. They are **not certified or deployment-ready**.
- Existing legacy seed data must be removed/migrated when contract version changes; do not leave two schemas in same database.
- Command v1 omits `parameters` entirely to avoid RTDB empty-object serialization ambiguity; only the AI intent schema contains a parameter object.
- FCM send requires a trusted worker/Cloud Functions trigger; decide availability and cost before deployment.
