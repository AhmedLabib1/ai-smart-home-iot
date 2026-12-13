from pathlib import Path

AI_ROOT = Path(__file__).resolve().parents[1]
MODEL_ID = 'MoritzLaurer/mDeBERTa-v3-base-mnli-xnli'
MODEL_DIR = AI_ROOT / 'models' / 'm2-nlp-mdeberta'
MANIFEST = MODEL_DIR / 'm2-manifest.json'
MODEL_FILES = ('config.json', 'model.safetensors', 'tokenizer.json',
               'tokenizer_config.json', 'special_tokens_map.json',
               'spm.model', 'added_tokens.json', 'README.md')
