"""Smart Lighting device simulator (Member 3).

Runs the lighting automation + command handling with a fake LDR and a fake
clock, so the full behaviour can be demonstrated and checked without the
ESP32. Every telemetry, ACK and settings object is validated against the
shared JSON schemas in contracts/.

Usage (from the repository root):
    python firmware/lighting/simulator.py            # scripted scenario
    python firmware/lighting/simulator.py --delay 1  # slower, for a demo
"""

import argparse
import copy
import json
import time
from datetime import datetime, timezone
from pathlib import Path
from zoneinfo import ZoneInfo

from jsonschema import Draft202012Validator

from automation import LightingController, SCHEDULE_TIMEZONE
from command_handler import CommandProcessor, EXECUTE, REJECT

PROJECT_ROOT = Path(__file__).resolve().parents[2]
CONTRACTS = PROJECT_ROOT / "contracts"
FIRMWARE_VERSION = "0.1.0"
COMMAND_EXPIRY_MS = 10_000  # proposed D07 default
TICK_MS = 60_000            # one simulated minute per tick


def load_json(relative):
    return json.loads((CONTRACTS / relative).read_text(encoding="utf-8"))


VALIDATORS = {
    name: Draft202012Validator(load_json(f"schemas/{name}.v1.schema.json"))
    for name in ("device-telemetry", "device-settings", "device-command", "device-ack")
}


def check(schema_name, obj):
    VALIDATORS[schema_name].validate(obj)
    return obj


def build_telemetry(light_raw, led_on, now_ms):
    return check("device-telemetry", {
        "version": "1.0",
        "device_id": "lighting",
        "last_seen_ms": now_ms,
        "sensors": {"light_raw": light_raw},
        "reported": {"led_on": led_on},
        "firmware_version": FIRMWARE_VERSION,
    })


def make_command(command_id, action, created_ms, source="manual"):
    return {
        "version": "1.0",
        "command_id": command_id,
        "device_id": "lighting",
        "action": action,
        "source": source,
        "requested_by": "sim_user_uid",
        "created_at_ms": created_ms,
        "expires_at_ms": created_ms + COMMAND_EXPIRY_MS,
        "status": "pending",
    }


def cairo_ms(text):
    """'2026-11-29 18:00' in Cairo local time -> UTC epoch ms."""
    local = datetime.strptime(text, "%Y-%m-%d %H:%M").replace(tzinfo=ZoneInfo(SCHEDULE_TIMEZONE))
    return int(local.timestamp() * 1000)


def fmt(now_ms):
    t = datetime.fromtimestamp(now_ms / 1000, tz=timezone.utc).astimezone(ZoneInfo(SCHEDULE_TIMEZONE))
    return t.strftime("%H:%M")


class SimulatedLightingDevice:
    def __init__(self, delay=0.0):
        self.controller = LightingController()
        self.commands = CommandProcessor()
        self.delay = delay

    def log(self, now_ms, msg):
        print(f"[{fmt(now_ms)} Cairo] {msg}")
        if self.delay:
            time.sleep(self.delay)

    def push_settings(self, settings, now_ms):
        error = self.controller.update_settings(settings)
        if error:
            self.log(now_ms, f"SETTINGS REJECTED ({error}); keeping previous settings")
        else:
            check("device-settings", settings)
            self.log(now_ms, f"Settings applied -> mode={self.controller.mode()}, "
                             f"threshold={settings['light_threshold_raw']}")

    def receive_command(self, command, now_ms):
        decision, ack, reason = self.commands.evaluate(command, now_ms)
        cid = command.get("command_id")
        if decision == EXECUTE:
            self.controller.apply_manual(command["action"])
            ack = self.commands.complete(cid, now_ms, success=True)
            self.log(now_ms, f"CMD {cid} {command['action']} -> executed, ACK completed")
        elif decision == REJECT:
            self.log(now_ms, f"CMD {cid} -> REJECTED ({reason})")
        else:
            self.log(now_ms, f"CMD {cid} -> ignored ({reason}), no new ACK")
            return None
        return check("device-ack", ack)

    def tick(self, light_raw, now_ms):
        led_on, changed_by = self.controller.step(light_raw, now_ms)
        telemetry = build_telemetry(light_raw, led_on, now_ms)
        note = f"  <- changed by {changed_by}" if changed_by else ""
        self.log(now_ms, f"light_raw={light_raw:4d} led_on={str(led_on):5s} "
                         f"mode={self.controller.mode()}{note}")
        return telemetry


def run_scenario(delay):
    device = SimulatedLightingDevice(delay)
    now = cairo_ms("2026-11-29 17:00")

    settings = load_json("examples/settings-lighting.json")  # auto on, threshold 400
    print("=== 1. Auto mode follows the LDR (threshold from settings)")
    device.push_settings(settings, now)
    for raw in (900, 600, 420, 380, 300, 420, 445, 460):
        device.tick(raw, now)
        now += TICK_MS

    print("\n=== 2. Manual command overrides auto until the next threshold edge")
    device.tick(250, now)               # dark -> auto turns LED ON
    now += TICK_MS
    device.receive_command(make_command("cmd_lighting_sim_001", "turn_off", now - 500), now)
    device.tick(250, now)               # still dark, but manual OFF holds
    now += TICK_MS
    device.tick(900, now)               # bright edge -> auto says OFF (already off)
    now += TICK_MS
    device.tick(200, now)               # new dark edge -> auto turns ON again
    now += TICK_MS

    print("\n=== 3. Negative cases: duplicate, expired, wrong action")
    dup = make_command("cmd_lighting_sim_001", "turn_off", now - 500)
    device.receive_command(dup, now)
    device.receive_command(make_command("cmd_lighting_sim_002", "turn_off", now - 60_000), now)
    bad = make_command("cmd_lighting_sim_003", "unlock", now - 500)
    device.receive_command(bad, now)

    print("\n=== 4. Invalid settings are rejected, last good settings kept")
    broken = copy.deepcopy(settings)
    broken["light_threshold_raw"] = 5000
    device.push_settings(broken, now)

    print("\n=== 5. Schedule 19:00-23:00 Cairo takes priority over auto")
    now = cairo_ms("2026-11-29 18:58")
    scheduled = copy.deepcopy(settings)
    scheduled["schedule"]["enabled"] = True
    device.push_settings(scheduled, now)
    for _ in range(4):                  # 18:58 .. 19:01, bright room
        device.tick(900, now)
        now += TICK_MS
    now = cairo_ms("2026-11-29 22:59")
    for _ in range(2):                  # crosses 23:00 -> off
        device.tick(100, now)
        now += TICK_MS

    print("\nAll telemetry, ACKs and settings validated against contracts/ schemas.")


def main():
    parser = argparse.ArgumentParser(description="Smart Lighting simulator")
    parser.add_argument("--delay", type=float, default=0.0,
                        help="seconds to pause after each log line (demo mode)")
    args = parser.parse_args()
    run_scenario(args.delay)


if __name__ == "__main__":
    main()
