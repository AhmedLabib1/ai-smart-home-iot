# Atrium: command-response optimization (Phase 4.2)

**Scope:** one ESP32 controls Lighting (Living + Outdoor), Garage indicator and Climate fan. Door and Security remain local. This patch changes **only the unified firmware**, not the Flutter command contract, Firebase Rules, device credentials, or pin wiring.

## Why a manual ON/OFF command could take 4-5 seconds

The previous single HTTPS task polled Lighting/Garage/Climate commands in round-robin order (900 ms target between polls). After a poll, it could perform **three telemetry PUT requests followed by three settings GET requests consecutively**. Each request could require a new HTTPS/TLS handshake or wait for a network timeout. The ESP32 main loop was responsive locally; the bottleneck was cloud request scheduling.

## Changes

1. **Prefer low-latency commands:** reduce the target delay between command-poll attempts to 300 ms (actual delay still includes HTTPS time), keep round-robin fairness among the three modules, and stop doing more network work immediately after queuing a command.
2. **ACK first:** deliver the matching acknowledgement before routine telemetry/settings. Failed ACKs retry with a short backoff so other modules are not blocked forever.
3. **One background operation per pass:** after three command polls, perform at most one due background HTTP operation. Rotate telemetries/settings fairly, with an urgent heartbeat safeguard when one module is over nine seconds behind. Send updated reported state soon after a successful ACK.
4. **Connection reuse (best effort):** use a persistent `HTTPClient` for the **same Firebase RTDB host**, with HTTPS certificate verification still enabled. Reuse is conditional on server keep-alive support; transport errors tear down the connection. Authentication hosts use their own temporary client.
5. **Initial settings:** fetch each module's settings once after signing in, so commands cannot accidentally use stale boot-default AUTO/MANUAL modes.
6. **Diagnostics:** `cloud` prints `command_poll_count`, `last_command_http_ms` and `max_command_http_ms`. These are HTTP request durations, **not** total button-to-LED latency.

Firmware telemetry identifies as `atrium-hub-phase4.2`.

## Deployment and measurement

1. From the project root, apply the patch with `git apply --check --ignore-space-change ...`, then `git apply --ignore-space-change ...` and `git diff --check`.
2. Open the existing sketch, **Verify**, then **Upload** to the same ESP32, using its existing private `secrets.h`. No new Firebase deploy or APK required.
3. In Arduino Serial Monitor (`115200`, `New Line`), enter `cloud`. Confirm Phase 4.2, `wifi=CONNECTED`, `device_authenticated=true`, and successful telemetry increasing **for all three modules**. Also enter `health` to check free heap.
4. In Flutter set Garage to Manual, tap its LED ON/OFF 5-10 times and measure the actual button-to-LED delay. Repeat for Living/Outdoor and Climate. Check that the app stays Pending until matching ACK and the reported state updates.
5. Compare typical and worst-case delay against the observed 4-5 seconds. **Do not assume any fixed speed:** Wi-Fi, Firebase response time, TLS reuse and command expiry can still limit performance.
6. Run the same test over the **2.4 GHz phone hotspot** as well as the home network; check that Garage and Climate stay Online in Flutter while Lighting also operates.

If you see repeated HTTP errors or abnormal free-heap drops, stop testing and revert **this patch** (`git apply -R --ignore-space-change ...`) before further deployments, then re-upload the previously working Phase 4.1 firmware. This reverse command assumes no overlapping edits have been made since applying Phase 4.2.

## Safety invariants

- Firebase Authentication and scoped permissions are unchanged.
- Command validation (creator, expiry, action, status and matching immutable ACK) is unchanged.
- Manual commands are still refused by Garage/Climate when in Automatic mode.
- Actual LEDs/fan change **only** on ESP32, and Flutter should reflect them after ACK/telemetry.
- TLS certificate verification is never disabled and tokens are not printed.
- Garage sensor health and LED anti-flicker logic from Phase 4.1 remain unchanged.
