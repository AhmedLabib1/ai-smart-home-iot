"""Read-only experiment: compare NLI ranking and abstention on development data.

No changes to the live interpreter, no downloads, no command dispatch. Scores
from different normalizations are not calibrated or directly comparable.
"""
import argparse
from collections import Counter
import json
import math
import sys
from pathlib import Path

from .config import MODEL_DIR
from .intent import CANDIDATES, MIN_MARGIN, MIN_SCORE, NON_ACTION_BLOCK, interpret
from .model import LocalNli

# Same candidate order and meanings as intent.py. Shorter same-language
# hypotheses are evaluated as an alternative, not installed into interpret().
SHORT = {
    'en': (
        'Lock the house door.',
        'Unlock the house door.',
        'Turn on the garage parking indicator light.',
        'Turn off the garage parking indicator light.',
        'Turn on the house lights.',
        'Turn off the house lights.',
        'Turn on the fan.',
        'Turn off the fan.',
        'Arm the security system.',
        'Disarm the security system.',
        'Silence the alarm while keeping security armed.',
        'Ask about the current status of a device, without changing it.',
        'Ask for an unrelated or unsupported operation.',
        'Give an unclear, incomplete, conditional or hypothetical request.',
        'Cancel a request or tell someone not to perform an action.',
        'Request several different actions at once.',
    ),
    'ar': (
        'أغلق قفل باب المنزل.',
        'افتح قفل باب المنزل.',
        'شغّل ضوء مؤشر ركن السيارة في الجراج.',
        'أطفئ ضوء مؤشر ركن السيارة في الجراج.',
        'شغّل إضاءة المنزل.',
        'أطفئ إضاءة المنزل.',
        'شغّل المروحة.',
        'أطفئ المروحة.',
        'فعّل نظام الحماية.',
        'ألغ تفعيل نظام الحماية.',
        'أوقف صوت الإنذار مع إبقاء نظام الحماية مفعلاً.',
        'اسأل عن حالة جهاز دون تغييرها.',
        'اطلب عملية غير مدعومة أو غير متعلقة بالأجهزة.',
        'قدّم طلباً غامضاً أو ناقصاً أو مشروطاً أو افتراضياً.',
        'ألغ طلباً سابقاً أو اطلب عدم تنفيذ إجراء.',
        'اطلب عدة إجراءات مختلفة في نفس الوقت.',
    ),
}
EXPECTED_ORDER = (
    ('door', 'lock'), ('door', 'unlock'),
    ('garage', 'turn_on'), ('garage', 'turn_off'),
    ('lighting', 'turn_on'), ('lighting', 'turn_off'),
    ('climate', 'turn_on'), ('climate', 'turn_off'),
    ('security', 'arm'), ('security', 'disarm'), ('security', 'silence_alarm'),
    (None, 'unsupported'), (None, 'unsupported'),
    (None, 'clarify'), (None, 'clarify'), (None, 'clarify'),
)


def softmax(values):
    if not values or any(not math.isfinite(v) for v in values):
        raise ValueError('Invalid logits')
    m = max(values)
    exp = [math.exp(v - m) for v in values]
    total = sum(exp)
    return [v / total for v in exp]


def score_variants(logits, entailment, contradiction):
    if len(logits) != len(CANDIDATES) or any(len(row) != 3 for row in logits):
        raise ValueError('Unexpected logit dimensions')
    if entailment not in range(3) or contradiction not in range(3) or entailment == contradiction:
        raise ValueError('Invalid label IDs')
    return {
        'three_way': [softmax(row)[entailment] for row in logits],
        'entail_vs_contra': [softmax([row[contradiction], row[entailment]])[1] for row in logits],
        'relative': softmax([row[entailment] for row in logits]),
    }


def raw_logits(model, text, hypotheses):
    """Identical tokenizer and forward-pass settings to model.py."""
    rows = []
    with model.torch.inference_mode():
        for start in range(0, len(hypotheses), model.batch_size):
            batch = hypotheses[start:start + model.batch_size]
            inputs = model.tokenizer(
                [text] * len(batch), batch, padding=True,
                truncation='only_first', max_length=384, return_tensors='pt',
            ).to(model.device)
            rows.extend(model.model(**inputs).logits.float().cpu().tolist())
    return rows


def matches(case, device, action):
    return device == case['device_id'] and action in case['intents']


def analyze_case(case, scores):
    ranked = sorted(range(len(scores)), key=lambda i: scores[i], reverse=True)
    i, j = ranked[:2]
    top = CANDIDATES[i]
    margin = scores[i] - scores[j]
    non_action_peak = max(scores[k] for k, c in enumerate(CANDIDATES) if c.device is None)
    raw_correct = matches(case, top.device, top.action)
    out = interpret(case['text'], lambda *_: scores)
    correct = matches(case, out['device_id'], out['intent']) and (
        not case.get('confirmation', False) or out['needs_confirmation']
    )
    if scores[i] < MIN_SCORE:
        reason = 'low_score'
    elif margin < MIN_MARGIN:
        reason = 'small_margin'
    elif top.device is None:
        reason = 'non_action_top'
    elif non_action_peak >= NON_ACTION_BLOCK:
        reason = 'non_action_veto'
    else:
        reason = 'action_proposed'
    return {
        'text': case['text'], 'language': case['language'],
        'expected_device': case['device_id'], 'expected_intents': case['intents'],
        'raw_correct': raw_correct, 'top_device': top.device, 'top_intent': top.action,
        'top_score': scores[i], 'margin': margin, 'non_action_peak': non_action_peak,
        'reason': reason, 'prediction': out, 'correct': correct,
        'ranked': [dict(device=CANDIDATES[k].device, intent=CANDIDATES[k].action,
                        index=k, score=scores[k]) for k in ranked],
    }


def summarize(records):
    action = [r for r in records if r['expected_device'] is not None]
    non_action = [r for r in records if r['expected_device'] is None]
    return {
        'cases': len(records),
        'action_cases': len(action),
        'correct_raw_action_top1': sum(r['raw_correct'] for r in action),
        'correct_action_after_gate': sum(r['correct'] for r in action),
        'correct_top1_but_blocked': sum(r['raw_correct'] and r['prediction']['device_id'] is None for r in action),
        'non_action_cases': len(non_action),
        'non_action_with_raw_action_top1': sum(r['top_device'] is not None for r in non_action),
        'false_actions_after_gate': sum(r['prediction']['device_id'] is not None for r in non_action),
        'wrong_actions_after_gate': sum(r['prediction']['device_id'] is not None and not r['correct'] for r in action),
        'overall_correct_after_gate': sum(r['correct'] for r in records),
        'action_gate_reasons': dict(Counter(r['reason'] for r in action)),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', choices=['cpu', 'cuda'], default='cpu')
    parser.add_argument('--batch-size', type=int, default=4)
    args = parser.parse_args()
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    if tuple((c.device, c.action) for c in CANDIDATES) != EXPECTED_ORDER:
        raise RuntimeError('Candidate order changed; review diagnostic hypotheses first')
    cases = json.loads(Path(__file__).with_name('eval_cases.json').read_text(encoding='utf-8'))
    if any(c['language'] not in SHORT for c in cases):
        raise ValueError('Diagnostic only supports en/ar development cases')
    print('Loading existing local model (no download)...', flush=True)
    model = LocalNli(device=args.device, batch_size=args.batch_size)
    labels = {str(k).lower(): int(v) for k, v in model.model.config.label2id.items()}
    entailment, contradiction = labels['entailment'], labels['contradiction']
    original = [c.hypothesis for c in CANDIDATES]
    results = {}
    for i, case in enumerate(cases, 1):
        # Language label is used ONLY in this diagnostic, not the live interpreter.
        for name, hypotheses in [('original', original), ('short_same_language', SHORT[case['language']])]:
            logits = raw_logits(model, case['text'], hypotheses)
            for method, scores in score_variants(logits, entailment, contradiction).items():
                key = f'{name}/{method}'
                results.setdefault(key, []).append(analyze_case(case, scores))
        print(f'[{i:02}/{len(cases)}] {case["language"]}: {case["text"]}', flush=True)

    summaries = {name: {'overall': summarize(rows), 'by_language': {
        lang: summarize([r for r in rows if r['language'] == lang]) for lang in sorted(SHORT)
    }} for name, rows in results.items()}
    report = {
        'model_revision': model.revision,
        'device': str(model.device),
        'note': 'Development-set diagnostic only. Alternative scores use original experimental gates for comparison; no calibration or deployment approval. No commands sent.',
        'thresholds': {'score': MIN_SCORE, 'margin': MIN_MARGIN, 'non_action_block': NON_ACTION_BLOCK},
        'summary': summaries, 'records': results,
    }
    path = MODEL_DIR / 'diagnostic.json'
    path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print('\nDIAGNOSTIC SUMMARY (development set only)')
    for name, summary in summaries.items():
        s = summary['overall']
        print(f'{name}: raw correct {s["correct_raw_action_top1"]}/{s["action_cases"]}; '
              f'accepted correct {s["correct_action_after_gate"]}/{s["action_cases"]}; '
              f'correct but blocked {s["correct_top1_but_blocked"]}; '
              f'false actions {s["false_actions_after_gate"]}; '
              f'wrong actions {s["wrong_actions_after_gate"]}')
    print(f'Report: {path}\nNo changes to interpreter or device commands.')


if __name__ == '__main__':
    main()
