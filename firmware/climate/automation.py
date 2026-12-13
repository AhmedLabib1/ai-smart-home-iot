def validate_thresholds(settings):
    on_threshold = settings["temperature_on_c"]
    off_threshold = settings["temperature_off_c"]

    if on_threshold <= off_threshold:
        raise ValueError(
            "ON threshold must be greater than OFF threshold"
        )


def calculate_fan_state(temperature, current_state, settings):

    validate_thresholds(settings)

    if not settings["auto_enabled"]:
        return current_state

    on_threshold = settings["temperature_on_c"]
    off_threshold = settings["temperature_off_c"]

    if temperature >= on_threshold:
        return True

    if temperature <= off_threshold:
        return False

    return current_state