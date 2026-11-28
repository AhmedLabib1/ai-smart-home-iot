import json
import re
import time

from pathlib import Path
from collections import OrderedDict
from copy import deepcopy

from jsonschema import validate, ValidationError


PROJECT_ROOT = Path(__file__).resolve().parents[2]

SCHEMAS_PATH = PROJECT_ROOT / "contracts" / "schemas"

COMMAND_SCHEMA = json.loads(
    (SCHEMAS_PATH / "device-command.v1.schema.json")
    .read_text(encoding="utf-8")
)

ACK_SCHEMA = json.loads(
    (SCHEMAS_PATH / "device-ack.v1.schema.json")
    .read_text(encoding="utf-8")
)


def current_time_ms():
    return time.time_ns() // 1_000_000


def build_ack(command_id, status, error_code=None):
    ack = {
        "version": "1.0",
        "command_id": command_id,
        "device_id": "climate",
        "status": status,
        "recorded_at_ms": current_time_ms(),
        "error_code": error_code
    }

    validate(instance=ack, schema=ACK_SCHEMA)

    return ack


class CommandHandler:

    def __init__(self):
        self.processed_commands = OrderedDict()
        self.cache_limit = 128

    def process_command(
        self,
        command,
        current_fan_state,
        settings
    ):

        if not isinstance(command, dict):
            raise ValueError("Invalid command object")

        command_id = command.get("command_id")

        if not isinstance(command_id, str) or not re.fullmatch(
            r"[A-Za-z0-9_-]{8,64}", command_id
        ):
            raise ValueError("Invalid command ID")

        if command.get("device_id") != "climate":
            raise ValueError("Wrong target device")

        # Prevent duplicate execution
        if command_id in self.processed_commands:

            saved_command, saved_ack = (
                self.processed_commands[command_id]
            )

            if saved_command != command:
                raise ValueError("Command ID conflict")

            return current_fan_state, deepcopy(saved_ack)

        fan_on = current_fan_state

        try:
            validate(
                instance=command,
                schema=COMMAND_SCHEMA
            )

        except ValidationError:
            ack = build_ack(
                command_id,
                "rejected",
                "INVALID_COMMAND"
            )

        else:
            now = current_time_ms()

            if command["expires_at_ms"] <= command["created_at_ms"]:
                ack = build_ack(
                    command_id,
                    "rejected",
                    "INVALID_COMMAND_TIME"
                )

            elif command["created_at_ms"] > now:
                ack = build_ack(
                    command_id,
                    "rejected",
                    "INVALID_COMMAND_TIME"
                )

            elif now >= command["expires_at_ms"]:
                ack = build_ack(
                    command_id,
                    "rejected",
                    "COMMAND_EXPIRED"
                )

            elif settings["auto_enabled"]:
                ack = build_ack(
                    command_id,
                    "rejected",
                    "AUTO_MODE_ENABLED"
                )

            else:
                fan_on = command["action"] == "turn_on"

                ack = build_ack(
                    command_id,
                    "completed"
                )

        self.processed_commands[command_id] = (
            deepcopy(command),
            deepcopy(ack)
        )

        if len(self.processed_commands) > self.cache_limit:
            self.processed_commands.popitem(last=False)

        return fan_on, ack


def main():

    handler = CommandHandler()

    settings_path = (
        PROJECT_ROOT
        / "contracts"
        / "examples"
        / "settings-climate.json"
    )

    settings = json.loads(
        settings_path.read_text(encoding="utf-8")
    )

    # Enable manual mode for local testing only
    settings["auto_enabled"] = False

    fan_on = False

    now = current_time_ms()

    command = {
        "version": "1.0",
        "command_id": "cmd_climate_001",
        "device_id": "climate",
        "action": "turn_on",
        "source": "manual",
        "requested_by": "demo_user",
        "created_at_ms": now,
        "expires_at_ms": now + 10_000,
        "status": "pending"
    }

    print("Received Command:")
    print(json.dumps(command, indent=2))

    fan_on, ack = handler.process_command(
        command,
        fan_on,
        settings
    )

    print("\nACK Response:")
    print(json.dumps(ack, indent=2))

    print(f"\nFan Status: {'ON' if fan_on else 'OFF'}")


if __name__ == "__main__":
    main()