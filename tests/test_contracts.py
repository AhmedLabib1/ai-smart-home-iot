import copy
import json
import unittest
from pathlib import Path
import yaml
from jsonschema import Draft202012Validator, ValidationError

ROOT = Path(__file__).resolve().parents[1]
C = ROOT / 'contracts'

def load(path):
    return json.loads((C / path).read_text(encoding='utf-8'))

def validate(schema, obj):
    Draft202012Validator(load('schemas/' + schema + '.v1.schema.json')).validate(obj)

class ContractTests(unittest.TestCase):
    SCHEMA_FIXTURE_PAIRS = [
        ('device-command', 'command-light-on.json'), ('device-command', 'command-face-unlock.json'),
        ('device-telemetry', 'telemetry-lighting.json'), ('device-telemetry', 'telemetry-door.json'), ('device-telemetry', 'telemetry-garage.json'), ('device-telemetry', 'telemetry-climate.json'), ('device-telemetry', 'telemetry-security.json'),
        ('device-ack', 'ack-light-on.json'), ('device-settings', 'settings-lighting.json'),
        ('device-settings', 'settings-climate.json'), ('device-settings', 'settings-door.json'), ('device-settings', 'settings-garage.json'), ('device-settings', 'settings-security.json'), ('device-alert', 'alert-security.json'),
        ('ai-intent', 'intent-light-on.json'), ('authorized-person', 'authorized-person.json'),
        ('face-verification-result', 'face-verification-unknown.json'), ('api-error', 'api-error.json')
    ]

    def test_schema_definitions(self):
        for p in sorted((C / 'schemas').glob('*.schema.json')):
            with self.subTest(schema=p.name):
                Draft202012Validator.check_schema(json.loads(p.read_text(encoding='utf-8')))

    def test_positive_fixtures(self):
        for schema, filename in self.SCHEMA_FIXTURE_PAIRS:
            with self.subTest(fixture=filename):
                validate(schema, load('examples/' + filename))

    def test_telemetry_rejects_wrong_types_and_unknown_keys(self):
        v = load('examples/telemetry-lighting.json')
        v['sensors']['light_raw'] = '450'  # number not string
        with self.assertRaises(ValidationError): validate('device-telemetry', v)
        v = load('examples/telemetry-door.json')
        v['reported']['physically_locked'] = True
        with self.assertRaises(ValidationError): validate('device-telemetry', v)

    def test_settings_rejects_cross_device_fields(self):
        v = load('examples/settings-lighting.json')
        v['temperature_on_c'] = 30  # climate-specific
        with self.assertRaises(ValidationError): validate('device-settings', v)

    def test_negative_wrong_device(self):
        a = load('examples/command-light-on.json')
        a['device_id'] = 'water_leak'
        with self.assertRaises(ValidationError): validate('device-command', a)

    def test_negative_device_action_mismatch(self):
        a = load('examples/command-light-on.json')
        a['action'] = 'unlock'
        with self.assertRaises(ValidationError): validate('device-command', a)

    def test_negative_forged_face_command(self):
        a = load('examples/command-light-on.json')
        a['source'] = 'face'
        with self.assertRaises(ValidationError): validate('device-command', a)

    def test_negative_command_fabricated_success(self):
        a = load('examples/command-light-on.json')
        a['status'] = 'completed'
        with self.assertRaises(ValidationError): validate('device-command', a)

    def test_command_v1_rejects_parameters_even_empty(self):
        a = load('examples/command-light-on.json')
        a['parameters'] = {}
        with self.assertRaises(ValidationError): validate('device-command', a)

    def test_negative_command_unknown_field(self):
        a = load('examples/command-light-on.json')
        a['gpio_pin'] = 23
        with self.assertRaises(ValidationError): validate('device-command', a)

    def test_negative_ack_is_not_pending(self):
        a = load('examples/ack-light-on.json')
        a['status'] = 'pending'
        with self.assertRaises(ValidationError): validate('device-ack', a)

    def test_negative_threshold_range(self):
        a = load('examples/settings-climate.json')
        a['temperature_on_c'] = 200
        with self.assertRaises(ValidationError): validate('device-settings', a)

    def test_negative_intent_confidence(self):
        a = load('examples/intent-light-on.json')
        a['confidence'] = 1.4
        with self.assertRaises(ValidationError): validate('ai-intent', a)

    def test_negative_face_person_biometric_leak(self):
        a = load('examples/authorized-person.json')
        a['embedding'] = [0.5,0.4]
        with self.assertRaises(ValidationError): validate('authorized-person', a)

    def test_every_fixture_has_consistent_version(self):
        for _,filename in self.SCHEMA_FIXTURE_PAIRS:
            with self.subTest(fixture=filename):
                self.assertEqual(load('examples/'+filename)['version'], '1.0')

    def test_openapi_parse(self):
        api = yaml.safe_load((C/'openapi.yaml').read_text(encoding='utf-8'))
        self.assertEqual(api['openapi'], '3.0.3')
        self.assertEqual(set(api['paths']), {
            '/assistant/transcribe','/assistant/interpret','/assistant/dispatch',
            '/faces/enrollments','/faces/enrollments/{person_id}','/faces/verify-demo'})
        self.assertIn('FirebaseIdToken',api['components']['securitySchemes'])

    def test_local_model_policy_and_voice_contract(self):
        api = yaml.safe_load((C / 'openapi.yaml').read_text(encoding='utf-8'))
        self.assertIn('/assistant/transcribe', api['paths'])
        transcribe = api['paths']['/assistant/transcribe']['post']
        self.assertIn('multipart/form-data', transcribe['requestBody']['content'])
        self.assertIn('503', transcribe['responses'])
        registry = yaml.safe_load((ROOT / 'services/ai/model-registry.example.yaml').read_text(encoding='utf-8'))
        self.assertEqual(registry['policy']['execution'], 'local_self_hosted')
        self.assertIs(registry['policy']['external_inference_api'], False)
        self.assertTrue(registry['policy']['no_runtime_download'])
        for m in registry['workloads'].values():
            self.assertIsNone(m['hf_repo_id'])  # no model falsely selected

    def test_proposed_rules_are_deny_by_default(self):
        rules = json.loads((ROOT/'firebase/database.rules.json').read_text(encoding='utf-8'))['rules']
        self.assertIs(rules['.read'], False)
        self.assertIs(rules['.write'], False)
        for typ in ('telemetry','commands','settings','acks'):
            self.assertIn(typ, rules['devices']['$device_id'])

    def test_no_secret_images_in_contract_example_names(self):
        for p in (C/'examples').iterdir():
            self.assertNotIn(p.suffix.lower(), ('.jpg','.jpeg','.png','.webp','.pem','.key'))

if __name__ == '__main__': unittest.main()
