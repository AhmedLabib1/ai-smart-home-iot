import json
import time
import argparse

from pathlib import Path
from itertools import cycle
from uuid import uuid4

from jsonschema import validate

if __package__:
    from .automation import (
        calculate_fan_state,
        validate_thresholds
    )
    from .command_handler import CommandHandler
else:
    from automation import (
        calculate_fan_state,
        validate_thresholds
    )
    from command_handler import CommandHandler


PROJECT_ROOT = Path(__file__).resolve().parents[2]

CONTRACTS_PATH = PROJECT_ROOT / "contracts"

SCHEMA_PATH = (
    CONTRACTS_PATH
    / "schemas"
    / "device-telemetry.v1.schema.json"
)

SETTINGS_SCHEMA_PATH = (
    CONTRACTS_PATH
    / "schemas"
    / "device-settings.v1.schema.json"
)

SETTINGS_PATH = (
    CONTRACTS_PATH
    / "examples"
    / "settings-climate.json"
)

SIMULATION_INTERVAL = 2

SENSOR_READINGS = [
    (29.2, 54.5),
    (29.6, 55.0),
    (30.2, 56.1),
    (31.5, 57.3),
    (29.0, 55.8),
    (27.8, 54.2)
]


def load_json(path):
    return json.loads(
        path.read_text(encoding="utf-8")
    )


def load_settings():
    settings = load_json(SETTINGS_PATH)
    schema = load_json(SETTINGS_SCHEMA_PATH)

    validate(instance=settings, schema=schema)

    if settings["device_id"] != "climate":
        raise ValueError("Invalid climate settings")

    validate_thresholds(settings)

    return settings


def build_telemetry(temperature, humidity, fan_on):
    return {
        "version": "1.0",
        "device_id": "climate",
        "last_seen_ms": time.time_ns() // 1_000_000,
        "sensors": {
            "temperature_c": temperature,
            "humidity_pct": humidity
        },
        "reported": {
            "fan_on": fan_on
        },
        "firmware_version": "0.1.0"
    }


def simulate_sensor():
    yield from cycle(SENSOR_READINGS)


class ClimateSimulator:

    def __init__(self):

        self.schema = load_json(SCHEMA_PATH)
        self.settings = load_settings()

        self.command_handler = CommandHandler()
        self.sensor = simulate_sensor()

        self.fan_on = False

        self.temperature = None
        self.humidity = None

        self.next_reading()

    def next_reading(self):

        temperature, humidity = next(self.sensor)

        candidate = build_telemetry(
            temperature,
            humidity,
            self.fan_on
        )

        validate(instance=candidate, schema=self.schema)

        self.temperature = temperature
        self.humidity = humidity

        self.apply_automation()

        return self.get_telemetry()

    def apply_automation(self):

        self.fan_on = calculate_fan_state(
            temperature=self.temperature,
            current_state=self.fan_on,
            settings=self.settings
        )

    def set_auto_mode(self, enabled):

        self.settings["auto_enabled"] = enabled

        if enabled:
            self.apply_automation()

    def get_telemetry(self):

        telemetry = build_telemetry(
            temperature=self.temperature,
            humidity=self.humidity,
            fan_on=self.fan_on
        )

        validate(
            instance=telemetry,
            schema=self.schema
        )

        return telemetry

    def execute_command(self, action):

        now = time.time_ns() // 1_000_000

        command = {
            "version": "1.0",
            "command_id": f"cmd_{uuid4().hex}",
            "device_id": "climate",
            "action": action,
            "source": "manual",
            "requested_by": "demo_user",
            "created_at_ms": now,
            "expires_at_ms": now + 10_000,
            "status": "pending"
        }

        self.fan_on, ack = (
            self.command_handler.process_command(
                command,
                self.fan_on,
                self.settings
            )
        )

        return ack

    def show_status(self):

        mode = (
            "AUTOMATIC"
            if self.settings["auto_enabled"]
            else "MANUAL"
        )

        fan_status = "ON" if self.fan_on else "OFF"

        print("\n======== SMART CLIMATE ========")
        print(f"Temperature : {self.temperature} C")
        print(f"Humidity    : {self.humidity} %")
        print(f"Fan         : {fan_status}")
        print(f"Mode        : {mode}")


def interactive_mode(simulator):

    while True:

        simulator.show_status()

        print("\n1. Next sensor reading")
        print("2. Enable automatic mode")
        print("3. Enable manual mode")
        print("4. Turn fan ON")
        print("5. Turn fan OFF")
        print("6. Show telemetry")
        print("0. Exit")

        choice = input("\nSelect option: ").strip()

        if choice == "1":
            simulator.next_reading()

        elif choice == "2":
            simulator.set_auto_mode(True)

        elif choice == "3":
            simulator.set_auto_mode(False)

        elif choice in ("4", "5"):

            action = (
                "turn_on"
                if choice == "4"
                else "turn_off"
            )

            ack = simulator.execute_command(action)

            print("\nACK Response:")
            print(json.dumps(ack, indent=2))

        elif choice == "6":

            telemetry = simulator.get_telemetry()

            print("\nTelemetry:")
            print(json.dumps(telemetry, indent=2))

        elif choice == "0":
            break

        else:
            print("Invalid option")


def continuous_mode(simulator):

    print("Continuous Climate Simulator")
    print("Press Ctrl+C to stop\n")

    while True:

        telemetry = simulator.get_telemetry()

        print(json.dumps(telemetry, indent=2))
        print("Telemetry validation passed!")
        print("-" * 45)

        time.sleep(SIMULATION_INTERVAL)

        simulator.next_reading()


def main():

    parser = argparse.ArgumentParser()

    parser.add_argument(
        "--interactive",
        action="store_true"
    )

    args = parser.parse_args()

    simulator = ClimateSimulator()

    try:

        if args.interactive:
            interactive_mode(simulator)
        else:
            continuous_mode(simulator)

    except (KeyboardInterrupt, EOFError):
        pass

    finally:
        print("\nClimate Simulator Stopped")


if __name__ == "__main__":
    main()