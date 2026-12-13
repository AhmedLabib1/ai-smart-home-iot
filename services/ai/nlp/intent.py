"""Contract-shaped intent mapping; no device writes, auth or dispatch."""
from dataclasses import dataclass
import math
from typing import Callable


@dataclass(frozen=True)
class Candidate:
    device: str | None
    action: str
    hypothesis: str


# Semantic hypotheses are scored by the NLI model, not matched as strings.
# Only pairs from contracts/device-action-matrix.md are eligible.
CANDIDATES = (
    Candidate('door', 'lock', 'The user requests locking the house door.'),
    Candidate('door', 'unlock', 'The user requests unlocking the house door.'),
    Candidate('garage', 'turn_on', 'The user requests switching on the garage parking indicator light.'),
    Candidate('garage', 'turn_off', 'The user requests switching off the garage parking indicator light.'),
    Candidate('lighting', 'turn_on', 'The user requests switching on the house lighting.'),
    Candidate('lighting', 'turn_off', 'The user requests switching off the house lighting.'),
    Candidate('climate', 'turn_on', 'The user requests switching on the fan.'),
    Candidate('climate', 'turn_off', 'The user requests switching off the fan.'),
    Candidate('security', 'arm', 'The user requests arming the security system.'),
    Candidate('security', 'disarm', 'The user requests disarming the security system.'),
    Candidate('security', 'silence_alarm', 'The user requests silencing the security alarm without disarming it.'),
    Candidate(None, 'unsupported', 'The user asks for information or current status, not an action.'),
    Candidate(None, 'unsupported', 'The user requests an unrelated or unsupported operation.'),
    Candidate(None, 'clarify', 'The user gives an ambiguous, incomplete, conditional or hypothetical command.'),
    Candidate(None, 'clarify', 'The user says not to perform an action or cancels a request.'),
    Candidate(None, 'clarify', 'The user requests multiple different actions at the same time.'),
)
MIN_SCORE = 0.70  # initial experimental settings, not calibrated probabilities
MIN_MARGIN = 0.15
NON_ACTION_BLOCK = 0.60
SENSITIVE = {('door', 'unlock'), ('security', 'disarm')}


def _result(intent, device, confidence, message, confirmation=False):
    return {'version': '1.0', 'intent': intent, 'device_id': device,
            'parameters': {}, 'confidence': round(float(confidence), 6),
            'needs_confirmation': confirmation, 'message': message}


def interpret(text: str, scorer: Callable[[str, list[str]], list[float]]) -> dict:
    if not isinstance(text, str) or not 1 <= len(text.strip()) <= 500:
        raise ValueError('Text must contain 1 to 500 characters')
    scores = list(scorer(text.strip(), [c.hypothesis for c in CANDIDATES]))
    if len(scores) != len(CANDIDATES) or any(not math.isfinite(s) or not 0 <= s <= 1 for s in scores):
        raise ValueError('Model returned invalid scores')
    ranked = sorted(range(len(scores)), key=lambda i: scores[i], reverse=True)
    i, j = ranked[:2]
    top, margin = scores[i], scores[i] - scores[j]
    best = CANDIDATES[i]
    if top < MIN_SCORE or margin < MIN_MARGIN:
        return _result('clarify', None, top, 'Please specify one device and one action.')
    if best.device is None:
        message = ('Please specify one clear action.' if best.action == 'clarify'
                   else 'This is not a supported device command. Status queries are not part of intent v1.')
        return _result(best.action, None, top, message)
    if any(scores[k] >= NON_ACTION_BLOCK for k, c in enumerate(CANDIDATES) if c.device is None):
        return _result('clarify', None, top, 'The request may not be a direct single command. Please clarify.')
    # Even a valid prediction is a proposal. Auth, mode, freshness and
    # confirmation are enforced by the trusted backend before any dispatch.
    confirm = (best.device, best.action) in SENSITIVE
    return _result(best.action, best.device, top,
                   'Candidate intent only; no command sent.' if not confirm else
                   'Sensitive candidate intent; authorization and explicit confirmation required. No command sent.',
                   confirm)
