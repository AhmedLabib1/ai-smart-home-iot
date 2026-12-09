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
