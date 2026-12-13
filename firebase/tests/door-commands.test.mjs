import { after, test } from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { randomUUID } from "node:crypto";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";

const databaseURL = "https://demo-smart-home-qa-default-rtdb.firebaseio.com";
const testEnv = await initializeTestEnvironment({
  projectId: "demo-smart-home-qa",
  database: {
    host: "127.0.0.1",
    port: 19000,
  },
});

after(() => testEnv.cleanup());

const user = testEnv.authenticatedContext("m1-user");
const secondUser = testEnv.authenticatedContext("m1-second");
const guest = testEnv.unauthenticatedContext();
const unapproved = testEnv.authenticatedContext("unapproved-account");
const device = id => testEnv.authenticatedContext("esp-" + id, { device_id: id });
await testEnv.withSecurityRulesDisabled(async (context) => {
  await context.database(databaseURL).ref("home_access").set({
    "m1-user": true,
    "m1-second": true,
    // Even if mistakenly approved, a device must never become a homeowner.
    "esp-lighting": true,
  });
});


function writeDoorCommand(account, uid, action) {
  const id = randomUUID();
  const now = Date.now();

  return account.database(databaseURL).ref(`devices/door/commands/${id}`).set({
    version: "1.0",
    command_id: id,
    device_id: "door",
    action,
    source: "manual",
    requested_by: uid,
    created_at_ms: now,
    expires_at_ms: now + 10_000,
    status: "pending",
  });
}

test("Approved homeowner can lock and unlock the door without any role", async () => {
  await assertSucceeds(writeDoorCommand(user, "m1-user", "lock"));
  await assertSucceeds(writeDoorCommand(user, "m1-user", "unlock"));
});

test("Another approved homeowner has the same door permissions", async () => {
  await assertSucceeds(writeDoorCommand(secondUser, "m1-second", "unlock"));
});
const deviceIds = ["door", "garage", "lighting", "climate", "security"];
const record = (actor, path) => actor.database(databaseURL).ref(path);
async function fixture(name) {
  const path = new URL("../../contracts/examples/" + name + ".json", import.meta.url);
  return JSON.parse(await readFile(path, "utf8"));
}

for (const id of deviceIds) {
  test(id + " telemetry and settings permissions", async () => {
    const path = "devices/" + id;
    const telemetry = await fixture("telemetry-" + id);
    telemetry.last_seen_ms = Date.now();
    const settings = await fixture("settings-" + id);
    const other = device(id === "door" ? "garage" : "door");
    const sensor = record(device(id), path + "/telemetry");
    await assertSucceeds(sensor.set(telemetry));
    await assertSucceeds(record(user, path + "/telemetry").once("value"));
    await assertFails(record(guest, path + "/telemetry").once("value"));
    await assertFails(record(other, path + "/telemetry").set(telemetry));
    await assertFails(record(user, path + "/telemetry").set(telemetry));
    await assertFails(sensor.child("sensors/unexpected").set(true));
    await assertFails(sensor.child("sensors/" + Object.keys(telemetry.sensors)[0]).remove());
    const config = record(user, path + "/settings");
    await assertSucceeds(config.set(settings));
    await assertSucceeds(record(secondUser, path + "/settings").set(settings));
    await assertSucceeds(record(device(id), path + "/settings").once("value"));
    await assertFails(record(other, path + "/settings").once("value"));
    await assertFails(record(device(id), path + "/settings").set(settings));
    await assertFails(record(unapproved, path + "/settings").set(settings));
    await assertFails(config.child("extra").set(1));
  });
}

test("Door auto-lock can be enabled by an approved homeowner only", async () => {
  const path = "devices/door/settings";
  const enabled = {...await fixture("settings-door"), auto_enabled: true};
  await assertSucceeds(record(user, path).set(enabled));
  await assertSucceeds(record(secondUser, path + "/auto_lock_seconds").set(15));
  await assertSucceeds(record(user, path + "/auto_enabled").set(false));
  await assertFails(record(device("door"), path + "/auto_enabled").set(true));
  await assertFails(record(unapproved, path + "/auto_enabled").set(true));
  await assertFails(record(user, path + "/auto_lock_seconds").set(301));
  await assertFails(record(user, path + "/auto_lock_seconds").set(4));
});

test("Unapproved or signed-out accounts cannot enter or control the home", async () => {
  await assertFails(record(unapproved, "devices/lighting/telemetry").once("value"));
  await assertFails(record(unapproved, "devices/lighting/settings").once("value"));
  await assertFails(record(unapproved, "events").once("value"));
  await assertFails(writeDoorCommand(unapproved, "unapproved-account", "unlock"));
  const unapprovedLegacyAdmin = testEnv.authenticatedContext(
    "unapproved-account", { role: "admin" });
  await assertFails(writeDoorCommand(unapprovedLegacyAdmin, "unapproved-account", "unlock"));
  await assertFails(record(guest, "devices/lighting/settings").once("value"));
});

test("Approval registry is server-managed and not a writable role", async () => {
  await assertSucceeds(record(user, "home_access/m1-user").once("value"));
  await assertFails(record(user, "home_access/m1-second").once("value"));
  await assertFails(record(user, "home_access/m1-second").set(true));
  await assertFails(record(unapproved, "home_access/unapproved-account").set(true));
  await assertFails(record(device("lighting"), "home_access/esp-lighting").once("value"));
  await assertFails(record(device("lighting"), "devices/lighting/settings").set(await fixture("settings-lighting")));
});

test("Command subscription and terminal ACK", async () => {
  const id = randomUUID();
  const path = "devices/lighting/commands";
  const cmd = await fixture("command-light-on");
  const now = Date.now();
  Object.assign(cmd, {command_id: id, requested_by: "m1-user",
    created_at_ms: now, expires_at_ms: now + 10000});
  const command = record(user, path + "/" + id);
  await assertSucceeds(command.set(cmd));
  await assertFails(command.set(cmd));
  await assertFails(command.remove());
  await assertSucceeds(record(device("lighting"), path).once("value"));
  await assertFails(record(device("door"), path).once("value"));

  const ackPath = "devices/lighting/acks/" + id;
  const ack = {version: "1.0", device_id: "lighting", command_id: id,
    status: "completed", recorded_at_ms: Date.now()};
  await assertFails(record(user, ackPath).set(ack));
  await assertFails(record(device("door"), ackPath).set(ack));
  const reply = record(device("lighting"), ackPath);
  await assertFails(reply.set({...ack, recorded_at_ms: -1}));
  await assertSucceeds(reply.set(ack));
  await assertSucceeds(record(user, ackPath).once("value"));
  await assertFails(reply.update({status: "failed"}));
  await assertFails(reply.remove());
  const missing = randomUUID();
  await assertFails(record(device("lighting"), "devices/lighting/acks/" + missing)
    .set({...ack, command_id: missing}));
});

test("Only valid manual client commands", async () => {
  const sample = await fixture("command-light-on");
  const now = Date.now();
  for (const changes of [{source:"assistant"}, {source:"face"}, {requested_by:"another-user"},
    {expires_at_ms: now-1000}, {expires_at_ms: now+10001}, {action:"unlock"}, {status:"completed"}]) {
    const id = randomUUID();
    await assertFails(record(user, "devices/lighting/commands/" + id).set({...sample,
      command_id:id, requested_by:"m1-user", created_at_ms:now,
      expires_at_ms:now+10000, ...changes}));
  }
});

test("Living and Outdoor lighting commands are distinct and authorized", async () => {
  for (const action of ["turn_on", "turn_off", "turn_on_outdoor", "turn_off_outdoor"]) {
    const id = randomUUID();
    const now = Date.now();
    const body = {
      version: "1.0", command_id: id, device_id: "lighting", action,
      source: "manual", requested_by: "m1-user", created_at_ms: now,
      expires_at_ms: now + 10000, status: "pending",
    };
    await assertSucceeds(record(user, `devices/lighting/commands/${id}`).set(body));
    await assertFails(record(device("lighting"), `devices/lighting/commands/${id}`).set(body));
  }
  const telemetry = await fixture("telemetry-lighting");
  telemetry.last_seen_ms = Date.now();
  await assertSucceeds(record(device("lighting"), "devices/lighting/telemetry").set(telemetry));
  await assertFails(record(device("lighting"), "devices/lighting/telemetry/sensors/outdoor_light_raw").set(4096));
  await assertFails(record(device("lighting"), "devices/lighting/telemetry/reported/outdoor_led_on").set("yes"));
  const settings = await fixture("settings-lighting");
  await assertSucceeds(record(user, "devices/lighting/settings").set(settings));
  await assertSucceeds(record(user, "devices/lighting/settings/outdoor_auto_enabled").set(true));
  await assertSucceeds(record(secondUser, "devices/lighting/settings/auto_enabled").set(false));
  await assertSucceeds(record(user, "devices/lighting/settings").update({
    auto_enabled: true,
    outdoor_auto_enabled: true,
  }));
  await assertFails(record(user, "devices/lighting/settings/outdoor_light_threshold_raw").set(4100));
});

test("Any approved homeowner can disarm security", async () => {
  for (const [actor, uid] of [[user, "m1-user"], [secondUser, "m1-second"]]) {
    const id = randomUUID();
    const now = Date.now();
    await assertSucceeds(record(actor, "devices/security/commands/" + id).set({
      version:"1.0", command_id:id, device_id:"security", action:"disarm", source:"manual",
      requested_by:uid, created_at_ms:now, expires_at_ms:now+10000, status:"pending"}));
  }
});

test("Settings boundaries and device enumeration", async () => {
  for (const id of ["door", "lighting"]) {
    await assertSucceeds(record(secondUser, `devices/${id}/settings`).set(await fixture("settings-" + id)));
  }
  await assertFails(record(secondUser, "devices/door/settings/auto_lock_seconds").set(9.5));
  await assertFails(record(secondUser, "devices/lighting/settings/light_threshold_raw").set(4096));
  await assertFails(record(secondUser, "devices/lighting/settings/schedule/off_time_local").set("25:30"));
  await assertFails(record(secondUser, "devices/unknown/settings").set({
    device_id:"unknown", version:"1.0", auto_enabled:true}));
});

test("Immutable device alerts and human list permissions", async () => {
  const id = randomUUID();
  const sample = {...await fixture("alert-security"), event_id:id, created_at_ms:Date.now()};
  const path = "events/" + id;
  const event = record(device("security"), path);
  await assertFails(record(user, path).set(sample));
  await assertFails(record(device("door"), path).set(sample));
  await assertFails(event.set({...sample, type:"face_denied"}));
  await assertFails(event.set({...sample, type:"door_open_too_long"}));
  await assertFails(event.set({...sample, extra:"invalid"}));
  await assertSucceeds(event.set(sample));
  await assertFails(event.remove());
  await assertSucceeds(record(user, "events").once("value"));
  await assertFails(record(guest, "events").once("value"));
  const newerId = randomUUID();
  await assertSucceeds(record(device("security"), `events/${newerId}`).set({
    ...sample, event_id: newerId, created_at_ms: sample.created_at_ms + 1,
  }));
  const latest = record(user, "events").orderByChild("created_at_ms").limitToLast(1);
  const snapshot = await assertSucceeds(latest.once("value"));
  assert.deepEqual(Object.keys(snapshot.val()), [newerId]);
});

// One physical ESP32 uses a LIGHTING identity plus explicit GARAGE and CLIMATE capabilities.
// Neither capability grants access to Door/Security or homeowner-only settings writes.
test("One ESP32 hub can write Lighting, Garage and Climate but not Door or Security", async () => {
  const hub = testEnv.authenticatedContext("one-esp32-hub", {
    device_id: "lighting", hub_garage: true, hub_climate: true,
  });
  const normalLighting = device("lighting");
  const telemetry = await fixture("telemetry-garage");
  telemetry.last_seen_ms = Date.now();
  await assertSucceeds(record(hub, "devices/garage/telemetry").set(telemetry));
  await assertFails(record(normalLighting, "devices/garage/telemetry").set(telemetry));
  await assertSucceeds(record(hub, "devices/lighting/settings").once("value"));
  await assertSucceeds(record(hub, "devices/garage/settings").once("value"));
  await assertSucceeds(record(hub, "devices/garage/commands").once("value"));
  await assertFails(record(hub, "devices/door/settings").once("value"));
  await assertFails(record(hub, "devices/door/telemetry").once("value"));
  await assertFails(record(hub, "devices/security/telemetry").once("value"));
  await assertSucceeds(record(hub, "devices/climate/settings").once("value"));
  await assertSucceeds(record(hub, "devices/climate/commands").once("value"));
  await assertFails(record(hub, "devices/climate/settings").set(await fixture("settings-climate")));
  const climateTelemetry = await fixture("telemetry-climate");
  climateTelemetry.last_seen_ms = Date.now();
  await assertSucceeds(record(hub, "devices/climate/telemetry").set(climateTelemetry));
  await assertFails(record(normalLighting, "devices/climate/telemetry").set(climateTelemetry));
  await assertFails(record(hub, "home_access/m1-user").once("value"));
  const cmdId = randomUUID();
  const now = Date.now();
  await assertSucceeds(record(user, `devices/garage/commands/${cmdId}`).set({
    version: "1.0", command_id: cmdId, device_id: "garage", action: "turn_on",
    source: "manual", requested_by: "m1-user", created_at_ms: now,
    expires_at_ms: now + 10_000, status: "pending",
  }));
  const ack = {version: "1.0", command_id: cmdId, device_id: "garage",
    status: "completed", recorded_at_ms: Date.now()};
  await assertFails(record(normalLighting, `devices/garage/acks/${cmdId}`).set(ack));
  await assertSucceeds(record(hub, `devices/garage/acks/${cmdId}`).set(ack));
});


test("Hub climate claim is independent of the garage claim", async () => {
  const lightingOnly = device("lighting");
  const garageOnly = testEnv.authenticatedContext("one-esp32-garage", {
    device_id: "lighting", hub_garage: true,
  });
  const climateOnly = testEnv.authenticatedContext("one-esp32-climate", {
    device_id: "lighting", hub_climate: true,
  });
  const c = await fixture("telemetry-climate");
  c.last_seen_ms = Date.now();
  const g = await fixture("telemetry-garage");
  g.last_seen_ms = Date.now();
  await assertFails(record(lightingOnly, "devices/climate/telemetry").set(c));
  await assertFails(record(garageOnly, "devices/climate/telemetry").set(c));
  await assertFails(record(climateOnly, "devices/garage/telemetry").set(g));
  await assertSucceeds(record(climateOnly, "devices/climate/telemetry").set(c));
  await assertSucceeds(record(garageOnly, "devices/garage/telemetry").set(g));
  await assertFails(record(climateOnly, "devices/door/commands").once("value"));
});

test("Garage heartbeat distinguishes sensor failure from an empty bay", async () => {
  const hub = testEnv.authenticatedContext("stable-garage-hub", {
    device_id: "lighting", hub_garage: true,
  });
  const good = await fixture("telemetry-garage");
  good.last_seen_ms = Date.now();
  good.sensors.sensor_ok = true;
  await assertSucceeds(record(hub, "devices/garage/telemetry").set(good));
  const invalid = {
    ...good,
    last_seen_ms: Date.now(),
    sensors: {sensor_ok: false},
  };
  await assertSucceeds(record(hub, "devices/garage/telemetry").set(invalid));
  await assertFails(record(hub, "devices/garage/telemetry").set({
    ...invalid, sensors: {sensor_ok: false, occupied: false, distance_cm: 0},
  }));
  await assertFails(record(hub, "devices/garage/telemetry").set({
    ...invalid, sensors: {sensor_ok: "unknown"},
  }));
  await assertFails(record(user, "devices/garage/telemetry").set(invalid));
});


test("Door hub claim authorizes only a servo-lock endpoint (not door sensors)", async () => {
  const hub = testEnv.authenticatedContext("one-esp32-door-capable", {
    device_id: "lighting", hub_garage: true, hub_climate: true, hub_door: true,
  });
  const noDoor = testEnv.authenticatedContext("one-esp32-without-door", {
    device_id: "lighting", hub_garage: true, hub_climate: true,
  });
  const doorOnly = testEnv.authenticatedContext("one-esp32-door-only", {
    device_id: "lighting", hub_door: true,
  });
  const t = await fixture("telemetry-door");
  t.last_seen_ms = Date.now();
  await assertSucceeds(record(hub, "devices/door/telemetry").set(t));
  await assertFails(record(noDoor, "devices/door/telemetry").set(t));
  await assertFails(record(hub, "devices/door/telemetry").set({
    ...t, sensors: {position_verified: true},
  }));
  await assertSucceeds(record(hub, "devices/door/settings").once("value"));
  await assertSucceeds(record(hub, "devices/door/commands").once("value"));
  await assertFails(record(hub, "devices/door/settings").set(await fixture("settings-door")));
  await assertFails(record(doorOnly, "devices/garage/commands").once("value"));
  await assertFails(record(doorOnly, "devices/climate/telemetry").once("value"));
  for (const action of ["lock", "unlock"]) {
    const id = randomUUID();
    const now = Date.now();
    const cmd = {version: "1.0", device_id: "door", action, command_id: id,
      source: "manual", requested_by: "m1-user", created_at_ms: now,
      expires_at_ms: now + 10000, status: "pending"};
    await assertSucceeds(record(user, `devices/door/commands/${id}`).set(cmd));
    await assertFails(record(hub, `devices/door/commands/${id}`).set(cmd));
    const ack = {version: "1.0", device_id: "door", command_id: id,
      recorded_at_ms: Date.now(), status: "completed"};
    await assertFails(record(noDoor, `devices/door/acks/${id}`).set(ack));
    await assertSucceeds(record(hub, `devices/door/acks/${id}`).set(ack));
  }
});


test("One ESP32 hub controls Security without gaining unrelated access", async () => {
  const fullHub = testEnv.authenticatedContext("one-esp32-security-hub", {
    device_id: "lighting", hub_garage: true, hub_climate: true,
    hub_door: true, hub_security: true,
  });
  const securityOnly = testEnv.authenticatedContext("one-esp32-security-only", {
    device_id: "lighting", hub_security: true,
  });
  const without = testEnv.authenticatedContext("one-esp32-without-security", {
    device_id: "lighting", hub_garage: true, hub_climate: true, hub_door: true,
  });
  const telemetry = await fixture("telemetry-security");
  telemetry.last_seen_ms = Date.now();
  telemetry.sensors.sensor_ready = false;
  telemetry.sensors.motion_detected = false;
  telemetry.reported.armed = false;
  await assertSucceeds(record(fullHub, "devices/security/telemetry").set(telemetry));
  await assertSucceeds(record(securityOnly, "devices/security/telemetry").set(telemetry));
  await assertFails(record(without, "devices/security/telemetry").set(telemetry));
  await assertFails(record(fullHub, "devices/security/telemetry").set({
    ...telemetry, sensors: {...telemetry.sensors, sensor_ready: "no"},
  }));
  await assertFails(record(fullHub, "devices/security/telemetry").set({
    ...telemetry, reported: {...telemetry.reported, alarm_on: "yes"},
  }));
  await assertSucceeds(record(fullHub, "devices/security/commands").once("value"));
  await assertSucceeds(record(fullHub, "devices/security/settings").once("value"));
  await assertFails(record(without, "devices/security/commands").once("value"));
  await assertFails(record(securityOnly, "devices/door/commands").once("value"));
  await assertFails(record(securityOnly, "devices/garage/telemetry").once("value"));
  await assertFails(record(securityOnly, "devices/security/settings").set(
    await fixture("settings-security")));
  await assertFails(record(securityOnly, "home_access/m1-user").once("value"));

  for (const action of ["arm", "disarm", "silence_alarm"]) {
    const id = randomUUID();
    const now = Date.now();
    const command = {version: "1.0", command_id: id, device_id: "security",
      action, source: "manual", requested_by: "m1-user",
      created_at_ms: now, expires_at_ms: now + 10000, status: "pending"};
    const path = `devices/security/commands/${id}`;
    await assertSucceeds(record(user, path).set(command));
    await assertFails(record(securityOnly, path).set(command));
    const ack = {version: "1.0", device_id: "security", command_id: id,
      status: "completed", recorded_at_ms: Date.now()};
    await assertFails(record(without, `devices/security/acks/${id}`).set(ack));
    await assertSucceeds(record(securityOnly, `devices/security/acks/${id}`).set(ack));
    await assertFails(record(securityOnly, `devices/security/acks/${id}`).set(ack));
  }
});

test("Security hub can publish only narrow motion events, not arbitrary alerts", async () => {
  const hub = testEnv.authenticatedContext("security-event-hub", {
    device_id: "lighting", hub_security: true,
  });
  const without = device("lighting");
  const id = randomUUID();
  const event = {...await fixture("alert-security"),
    event_id: id, created_at_ms: Date.now()};
  const path = `events/${id}`;
  await assertFails(record(without, path).set(event));
  await assertFails(record(hub, path).set({...event, device_id: "door"}));
  await assertFails(record(hub, path).set({...event, type: "device_error"}));
  await assertFails(record(hub, path).set({...event, severity: "warning"}));
  await assertFails(record(hub, path).set({...event, message_code: "ARBITRARY_ALERT"}));
  await assertSucceeds(record(hub, path).set(event));
  await assertSucceeds(record(hub, path).once("value")); // idempotency check by exact ID
  await assertFails(record(hub, "events").once("value")); // no device list access
  await assertSucceeds(record(user, "events").once("value"));
  await assertFails(record(hub, path).remove());
  await assertFails(record(hub, path).set(event));
});
