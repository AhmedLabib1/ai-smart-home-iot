"""Explicit online setup; inference never downloads model files."""
import argparse
import hashlib
import importlib.metadata
import json
import re
from pathlib import Path
from .config import MODEL_ID, MODEL_DIR, MANIFEST, MODEL_FILES


def sha256(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--revision', help='Optional full immutable HF commit SHA')
    args = parser.parse_args()
    from huggingface_hub import HfApi, snapshot_download

    previous = json.loads(MANIFEST.read_text(encoding='utf-8')) if MANIFEST.exists() else None
    if args.revision and not re.fullmatch(r'[0-9a-f]{40}', args.revision):
        parser.error('--revision must be a full 40-character commit SHA')
    if previous and args.revision and previous['revision'] != args.revision:
        parser.error('A different revision is already pinned; use a fresh model directory')
    revision = args.revision or (previous['revision'] if previous else None)
    info = HfApi().model_info(MODEL_ID, revision=revision, token=False)
    revision = info.sha
    if not revision or not re.fullmatch(r'[0-9a-f]{40}', revision):
        raise RuntimeError('Could not resolve immutable model revision')
    license_name = getattr(info.card_data, 'license', None)
    if license_name != 'mit':
        raise RuntimeError(f'Expected MIT model card license, received {license_name!r}; review first')
    print(f'Downloading {MODEL_ID} at {revision}', flush=True)
    snapshot_download(repo_id=MODEL_ID, revision=revision, local_dir=MODEL_DIR,
                      allow_patterns=list(MODEL_FILES), token=False)
    for name in ('config.json', 'model.safetensors', 'tokenizer.json', 'tokenizer_config.json'):
        if not (MODEL_DIR / name).is_file():
            raise RuntimeError(f'Missing required model file: {name}')
    files = {name: {'sha256': sha256(MODEL_DIR / name), 'bytes': (MODEL_DIR / name).stat().st_size}
             for name in MODEL_FILES if (MODEL_DIR / name).is_file()}
    if previous and previous['files'] != files:
        raise RuntimeError('Downloaded files differ from previously recorded checksums')
    record = {
        'model_id': MODEL_ID, 'revision': revision, 'tokenizer_revision': revision,
        'license': license_name, 'architecture': 'DebertaV2ForSequenceClassification',
        'model_card': f'https://huggingface.co/{MODEL_ID}/tree/{revision}',
        'weight_format': 'safetensors', 'files': files,
        'directory': str(MODEL_DIR.resolve()),
        'runtime_versions': {name: importlib.metadata.version(name) for name in
                             ('torch', 'transformers', 'huggingface-hub', 'tokenizers', 'safetensors')},
        'status': 'candidate_not_approved', 'runtime_download': False,
    }
    MANIFEST.write_text(json.dumps(record, indent=2) + '\n', encoding='utf-8')
    print(f'Model ready: {MODEL_DIR}\nRevision: {revision}\nManifest: {MANIFEST}')


if __name__ == '__main__':
    main()
