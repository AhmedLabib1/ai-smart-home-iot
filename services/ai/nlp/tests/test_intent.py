import json
from pathlib import Path
import unittest
from jsonschema import Draft202012Validator
from nlp.intent import CANDIDATES, interpret


class IntentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        root = Path(__file__).resolve().parents[4]
        path = root / 'contracts' / 'schemas' / 'ai-intent.v1.schema.json'
        cls.validator = Draft202012Validator(json.loads(path.read_text(encoding='utf-8')))

    def scored(self, indices):
        def scorer(text, hypotheses):
            self.assertEqual(len(hypotheses), len(CANDIDATES))
            return [indices.get(i, 0.02) for i in range(len(hypotheses))]
        result = interpret('test request', scorer)
        self.validator.validate(result)
        return result

    def test_all_allowed_pairs(self):
        for i, c in enumerate(CANDIDATES):
            if c.device is None:
                continue
            with self.subTest(device=c.device, action=c.action):
                out = self.scored({i: .96})
                self.assertEqual((out['device_id'], out['intent']), (c.device, c.action))
                self.assertEqual(out['needs_confirmation'], (c.device, c.action) in {('door','unlock'), ('security','disarm')})

    def test_low_confidence(self):
        self.assertEqual(self.scored({4: .50})['intent'], 'clarify')

    def test_ambiguous(self):
        self.assertIsNone(self.scored({2: .91, 4: .88})['device_id'])

    def test_nonaction_guard(self):
        self.assertEqual(self.scored({4: .96, 11: .65})['intent'], 'clarify')

    def test_unsupported(self):
        self.assertEqual(self.scored({12: .95})['intent'], 'unsupported')

    def test_negative_request(self):
        self.assertEqual(self.scored({14: .96})['intent'], 'clarify')

    def test_input_length(self):
        for invalid in ('', ' ', 'x' * 501, None):
            with self.assertRaises(ValueError):
                interpret(invalid, lambda *_: [])

    def test_invalid_scores(self):
        for values in ([], [float('nan')] * len(CANDIDATES), [1.1] * len(CANDIDATES)):
            with self.assertRaises(ValueError):
                interpret('test', lambda *_: values)


if __name__ == '__main__':
    unittest.main()
