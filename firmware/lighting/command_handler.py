"""Smart Lighting command validation and ACK building (Member 3).

Implements the device side of the command contract:
  contracts/schemas/device-command.v1.schema.json
  contracts/schemas/device-ack.v1.schema.json

Flow per command read from /devices/lighting/commands/{command_id}:
  1. Already seen this command_id?  -> IGNORE (its ACK already exists and
     ACKs are write-once, so never write a second one or re-execute).
  2. Malformed / wrong device / unsupported action / expired?
                                       -> REJECT with a terminal ACK.
  3. Otherwise                         -> EXECUTE, then the caller writes a
     'completed' (or 'failed') ACK with build_ack().

The command record itself is never modified (it stays 'pending').
"""

import re
from collections import OrderedDict

DEVICE_ID = "lighting"
CONTRACT_VERSION = "1.0"
ALLOWED_ACTIONS = ("turn_on", "turn_off")
ALLOWED_SOURCES = ("manual", "assistant")  # 'face' is door-only

# Allow small clock differences between phone and ESP32 when checking that a
# command was not created "in the future".
DEFAULT_CLOCK_SKEW_MS = 5_000
DEFAULT_DEDUPE_CAPACITY = 64

REQUIRED_FIELDS = (
    "version", "command_id", "device_id", "action", "source",
    "requested_by", "created_at_ms", "expires_at_ms", "status",
)
_COMMAND_ID = re.compile(r"^[A-Za-z0-9_-]{8,64}$")

# Error codes written into rejected ACKs (error_code, max 64 chars).
ERR_INVALID_COMMAND = "INVALID_COMMAND"
ERR_WRONG_DEVICE = "WRONG_DEVICE"
ERR_UNSUPPORTED_ACTION = "UNSUPPORTED_ACTION"
ERR_UNSUPPORTED_SOURCE = "UNSUPPORTED_SOURCE"
ERR_EXPIRED = "EXPIRED"
ERR_NOT_YET_VALID = "CREATED_IN_FUTURE"
ERR_ACTUATOR_FAILURE = "ACTUATOR_FAILURE"

EXECUTE = "execute"
REJECT = "reject"
IGNORE = "ignore"


def _is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def build_ack(command_id, status, now_ms, error_code=None):
    """Build an immutable terminal ACK matching device-ack.v1."""
    if status not in ("completed", "failed", "rejected"):
        raise ValueError(f"invalid ACK status: {status}")
    return {
        "version": CONTRACT_VERSION,
        "command_id": command_id,
        "device_id": DEVICE_ID,
        "status": status,
        "recorded_at_ms": now_ms,
        "error_code": error_code,
    }


class CommandProcessor:
    """Validates incoming lighting commands and remembers processed IDs."""

    def __init__(self, dedupe_capacity=DEFAULT_DEDUPE_CAPACITY,
                 clock_skew_ms=DEFAULT_CLOCK_SKEW_MS):
        self.clock_skew_ms = clock_skew_ms
        self.dedupe_capacity = dedupe_capacity
        # Bounded, insertion-ordered set of processed command IDs.
        # (On the ESP32 the last few IDs are also kept in NVS across reboot.)
        self._seen = OrderedDict()

    def seen(self, command_id):
        return command_id in self._seen

    def _remember(self, command_id):
        self._seen[command_id] = True
        while len(self._seen) > self.dedupe_capacity:
            self._seen.popitem(last=False)  # drop the oldest

    def evaluate(self, command, now_ms, path_command_id=None):
        """Decide what to do with one command.

        Returns (decision, ack, reason):
          (EXECUTE, None, None)       -> actuate, then call complete()
          (REJECT, ack_dict, code)    -> write ack_dict, do not actuate
          (IGNORE, None, reason)      -> do nothing (duplicate / unusable id)
        """
        if not isinstance(command, dict):
            return IGNORE, None, "not an object"

        command_id = command.get("command_id")
        # Without a usable ID we cannot write an ACK at /acks/{command_id}.
        if not isinstance(command_id, str) or not _COMMAND_ID.match(command_id):
            return IGNORE, None, "missing or malformed command_id"
        if path_command_id is not None and path_command_id != command_id:
            return IGNORE, None, "command_id does not match its RTDB key"

        if self.seen(command_id):
            return IGNORE, None, "duplicate command_id"

        code = self._check(command, now_ms)
        self._remember(command_id)
        if code is not None:
            return REJECT, build_ack(command_id, "rejected", now_ms, code), code
        return EXECUTE, None, None

    def complete(self, command_id, now_ms, success=True):
        """ACK to write after trying to actuate an accepted command."""
        if success:
            return build_ack(command_id, "completed", now_ms)
        return build_ack(command_id, "failed", now_ms, ERR_ACTUATOR_FAILURE)

    def _check(self, command, now_ms):
        if any(field not in command for field in REQUIRED_FIELDS):
            return ERR_INVALID_COMMAND
        if set(command) - set(REQUIRED_FIELDS):
            return ERR_INVALID_COMMAND
        if command["version"] != CONTRACT_VERSION or command["status"] != "pending":
            return ERR_INVALID_COMMAND

        created = command["created_at_ms"]
        expires = command["expires_at_ms"]
        if not _is_int(created) or not _is_int(expires) or expires <= created:
            return ERR_INVALID_COMMAND
        requested_by = command["requested_by"]
        if not isinstance(requested_by, str) or not 1 <= len(requested_by) <= 128:
            return ERR_INVALID_COMMAND

        if command["device_id"] != DEVICE_ID:
            return ERR_WRONG_DEVICE
        if command["action"] not in ALLOWED_ACTIONS:
            return ERR_UNSUPPORTED_ACTION
        if command["source"] not in ALLOWED_SOURCES:
            return ERR_UNSUPPORTED_SOURCE

        if now_ms > expires:
            return ERR_EXPIRED
        if created > now_ms + self.clock_skew_ms:
            return ERR_NOT_YET_VALID
        return None
