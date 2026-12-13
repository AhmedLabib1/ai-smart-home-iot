"""Actual local PyTorch inference, not keyword matching or a hosted API."""
import json
import os
from .config import MODEL_ID, MODEL_DIR, MANIFEST
from .download_model import sha256


class LocalNli:
    def __init__(self, device='cpu', batch_size=4, verify=True):
        if not MANIFEST.is_file():
            raise RuntimeError('Run python -m nlp.download_model first')
        record = json.loads(MANIFEST.read_text(encoding='utf-8'))
        if record['model_id'] != MODEL_ID:
            raise RuntimeError('Unexpected model manifest')
        if verify:
            for name, meta in record['files'].items():
                path = MODEL_DIR / name
                if not path.is_file() or sha256(path) != meta['sha256']:
                    raise RuntimeError(f'Model checksum mismatch: {name}')
        # Must be set before importing HF libraries.
        os.environ['HF_HUB_OFFLINE'] = '1'
        os.environ['TRANSFORMERS_OFFLINE'] = '1'
        os.environ['HF_HUB_DISABLE_TELEMETRY'] = '1'
        import torch
        from transformers import AutoModelForSequenceClassification, AutoTokenizer
        if device == 'cuda' and not torch.cuda.is_available():
            raise RuntimeError('CUDA is unavailable in this PyTorch installation')
        if batch_size < 1:
            raise ValueError('Batch size must be positive')
        self.torch = torch
        self.device = torch.device(device)
        self.batch_size = batch_size
        self.revision = record['revision']
        self.tokenizer = AutoTokenizer.from_pretrained(str(MODEL_DIR), local_files_only=True,
                                                        trust_remote_code=False)
        self.model = AutoModelForSequenceClassification.from_pretrained(
            str(MODEL_DIR), local_files_only=True, trust_remote_code=False,
            use_safetensors=True, dtype=torch.float32).to(self.device).eval()
        labels = {str(k).lower(): int(v) for k, v in self.model.config.label2id.items()}
        if set(labels) != {'entailment', 'neutral', 'contradiction'}:
            raise RuntimeError(f'Unexpected NLI labels: {labels}')
        self.entailment = labels['entailment']

    def score(self, text, hypotheses):
        result = []
        with self.torch.inference_mode():
            for start in range(0, len(hypotheses), self.batch_size):
                batch = hypotheses[start:start + self.batch_size]
                inputs = self.tokenizer([text] * len(batch), batch, padding=True,
                                        truncation='only_first', max_length=384,
                                        return_tensors='pt').to(self.device)
                logits = self.model(**inputs).logits
                # Independent 3-way NLI entailment probability per pair;
                # not a forced softmax across the device list.
                result.extend(logits.softmax(dim=-1)[:, self.entailment].cpu().tolist())
        return result
