import json
import time
from pathlib import Path
from itertools import cycle

from jsonschema import validate

from automation import (
    calculate_fan_state,
    validate_thresholds
)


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


def main():
    schema = load_json(SCHEMA_PATH)
    settings = load_settings()

    fan_on = False

    print("Climate Simulator Started")
    print("Settings loaded successfully")
    print(json.dumps(settings, indent=2))
    print("Press Ctrl+C to stop\n")

    try:
        for temperature, humidity in simulate_sensor():

            previous_state = fan_on

            fan_on = calculate_fan_state(
                temperature=temperature,
                current_state=fan_on,
                settings=settings
            )

            telemetry = build_telemetry(
                temperature=temperature,
                humidity=humidity,
                fan_on=fan_on
            )

            validate(instance=telemetry, schema=schema)

            if previous_state != fan_on:
                print(
                    f"Fan switched {'ON' if fan_on else 'OFF'}"
                )

            print(json.dumps(telemetry, indent=2))
            print("Telemetry validation passed!")
            print("-" * 45)

            time.sleep(SIMULATION_INTERVAL)

    except KeyboardInterrupt:
        print("\nClimate Simulator Stopped")


if __name__ == "__main__":
    main()