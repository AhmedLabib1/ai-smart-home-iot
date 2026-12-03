import { after, test } from "node:test";
import { randomUUID } from "node:crypto";
import { assertFails, initializeTestEnvironment } from "@firebase/rules-unit-testing";

const env = await initializeTestEnvironment({
  projectId: "demo-smart-home-qa",
  storage: { host: "127.0.0.1", port: 19199 },
});
after(() => env.cleanup());

test("Storage denies client uploads and access to existing objects", async () => {
  const path = "qa/" + randomUUID();
  await env.withSecurityRulesDisabled(async context => {
    await context.storage().ref(path).putString("sample");
  });
  try {
    for (const actor of [
      env.unauthenticatedContext(),
      env.authenticatedContext("user", { role: "user" }),
      env.authenticatedContext("admin", { role: "admin" }),
      env.authenticatedContext("door", { device_id: "door" }),
    ]) {
      const ref = actor.storage().ref(path);
      await assertFails(ref.getMetadata());
      await assertFails(ref.putString("sample"));
      await assertFails(ref.delete());
    }
  } finally {
    await env.withSecurityRulesDisabled(context => context.storage().ref(path).delete());
  }
});
