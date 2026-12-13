"""Evaluate the real local model against synthetic Arabic/English commands."""
import argparse
import json
import math
import platform
import statistics
import sys
import time
from pathlib import Path
from .config import MODEL_DIR
from .intent import interpret, MIN_SCORE, MIN_MARGIN, NON_ACTION_BLOCK
from .model import LocalNli


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--device', choices=['cpu', 'cuda'], default='cpu')
    parser.add_argument('--batch-size', type=int, default=4)
    args = parser.parse_args()
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    from jsonschema import Draft202012Validator
    schema = Path(__file__).resolve().parents[3] / 'contracts' / 'schemas' / 'ai-intent.v1.schema.json'
    validator = Draft202012Validator(json.loads(schema.read_text(encoding='utf-8')))
    cases = json.loads(Path(__file__).with_name('eval_cases.json').read_text(encoding='utf-8'))
    print('Loading local model...', flush=True)
    model = LocalNli(device=args.device, batch_size=args.batch_size)
    # One warmup excluded from latency measurements.
    interpret('Turn on the lights.', model.score)
    records = []
    for i, case in enumerate(cases, 1):
        t0 = time.perf_counter()
        out = interpret(case['text'], model.score)
        ms = (time.perf_counter() - t0) * 1000
        validator.validate(out)
        is_action = out['device_id'] is not None
        exact = out['device_id'] == case['device_id'] and out['intent'] in case['intents']
        ok = exact and (not case.get('confirmation', False) or out['needs_confirmation'])
        record = {**case, 'prediction': out, 'correct': ok, 'latency_ms': round(ms, 1),
                  'false_action': case['device_id'] is None and is_action,
                  'wrong_action': is_action and not ok}
        records.append(record)
        print(f"[{i:02}/{len(cases)}] {'OK' if ok else 'MISS'} {case['language']}: {case['text']} -> {out['device_id']}/{out['intent']} ({ms:.0f} ms)", flush=True)

    def metrics(rows):
        lat = sorted(r['latency_ms'] for r in rows)
        no_action = [r for r in rows if r['device_id'] is None]
        positives = [r for r in rows if r['device_id'] is not None]
        return {'cases': len(rows), 'correct': sum(r['correct'] for r in rows),
                'accuracy': round(sum(r['correct'] for r in rows) / len(rows), 4),
                'action_cases': len(positives),
                'correct_action_cases': sum(r['correct'] for r in positives),
                'non_action_cases': len(no_action),
                'false_actions': sum(r['false_action'] for r in no_action),
                'wrong_action_predictions': sum(r['wrong_action'] for r in rows),
                'latency_p50_ms': round(statistics.median(lat), 1),
                'latency_p95_ms': lat[math.ceil(.95 * len(lat)) - 1]}

    summary = {'overall': metrics(records),
               'by_language': {lang: metrics([r for r in records if r['language'] == lang])
                               for lang in sorted({r['language'] for r in records})}}
    report = {'model_revision': model.revision, 'device': str(model.device),
              'batch_size': args.batch_size, 'platform': platform.platform(),
              'processor': platform.processor(), 'python': platform.python_version(),
              'torch': model.torch.__version__,
              'thresholds': {'score': MIN_SCORE, 'margin': MIN_MARGIN, 'non_action_block': NON_ACTION_BLOCK},
              'dataset': 'Synthetic developer-authored examples; not an independent test set or real user recordings.',
              'summary': summary, 'records': records}
    path = MODEL_DIR / 'evaluation.json'
    path.write_text(json.dumps(report, ensure_ascii=False, indent=2) + '\n', encoding='utf-8')
    print('\n' + json.dumps(summary, indent=2))
    print(f'Report: {path}\nCandidate only: no deployment approval and no device commands sent.')


if __name__ == '__main__':
    main()
