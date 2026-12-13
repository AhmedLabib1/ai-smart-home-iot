import unittest
from nlp.diagnose import analyze_case, score_variants, summarize, SHORT, EXPECTED_ORDER
from nlp.intent import CANDIDATES


class DiagnosticTests(unittest.TestCase):
    def setUp(self):
        self.action = {'text': 'Turn on the lights', 'language': 'en',
                       'device_id': 'lighting', 'intents': ['turn_on']}
        self.nonaction = {'text': 'Are the lights on?', 'language': 'en',
                          'device_id': None, 'intents': ['clarify', 'unsupported']}

    def test_candidate_order(self):
        self.assertEqual(tuple((c.device, c.action) for c in CANDIDATES), EXPECTED_ORDER)
        self.assertTrue(all(len(values) == len(CANDIDATES) for values in SHORT.values()))

    def test_normalizations(self):
        logits = [[-2., 3., 1.]] * len(CANDIDATES)
        variants = score_variants(logits, 0, 2)
        self.assertGreater(variants['entail_vs_contra'][0], variants['three_way'][0])
        self.assertAlmostEqual(sum(variants['relative']), 1.0)

    def test_correct_ranking_blocked(self):
        scores = [0.02] * len(CANDIDATES)
        scores[4] = 0.49
        record = analyze_case(self.action, scores)
        self.assertTrue(record['raw_correct'])
        self.assertEqual(record['reason'], 'low_score')
        self.assertIsNone(record['prediction']['device_id'])
        self.assertEqual(summarize([record])['correct_top1_but_blocked'], 1)

    def test_false_actions_separate_from_wrong_command(self):
        scores = [0.02] * len(CANDIDATES)
        scores[5] = 0.95
        rows = [analyze_case(self.action, scores), analyze_case(self.nonaction, scores)]
        stats = summarize(rows)
        self.assertEqual(stats['false_actions_after_gate'], 1)
        self.assertEqual(stats['wrong_actions_after_gate'], 1)
        self.assertEqual(stats['correct_action_after_gate'], 0)

    def test_non_action_veto(self):
        scores = [0.02] * len(CANDIDATES)
        scores[4], scores[11] = 0.95, 0.65
        record = analyze_case(self.action, scores)
        self.assertEqual(record['reason'], 'non_action_veto')
        self.assertIsNone(record['prediction']['device_id'])


if __name__ == '__main__':
    unittest.main()
