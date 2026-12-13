# M2 - Local NLP candidate (experiment 1)

This is a real PyTorch NLI model experiment, **not** a rule-based phrase matcher.
It lives in `services/ai/nlp/` only and does not modify M1's shared service,
Flutter, Firebase, contracts or firmware. It only proposes an intent; it
cannot create commands or actuate devices. Model choice is not frozen.

## Model
- [MoritzLaurer/mDeBERTa-v3-base-mnli-xnli](https://huggingface.co/MoritzLaurer/mDeBERTa-v3-base-mnli-xnli), MIT license per model card. Multilingual NLI, ~0.3B parameters.
- The first explicit download resolves the current commit to its full immutable SHA, verifies the card's license, and records revision, file SHA-256s, sizes, tokenizer revision and runtime versions in `models/m2-nlp-mdeberta/m2-manifest.json`. Re-running reuses the pinned revision; `--revision FULL_SHA` is also supported on another machine. The model directory is ignored by the existing root `.gitignore`.
- Only safetensors and required tokenizer/config files are downloaded; about 580 MB based on the current model tree, excluding dependencies. FP32 inference on CPU initially, optional CUDA with a compatible PyTorch install. Actual memory and latency must be measured on the target laptop. Runtime loads from the local directory, checks file digests and enables offline mode. No hosted inference and no automatic model downloads.

## Windows CMD setup (run inside services/ai)

```cmd
py -3.11 -m venv .venv
.venv\Scripts\activate.bat
python -m pip install torch==2.7.1 --index-url https://download.pytorch.org/whl/cpu
python -m pip install -r nlp\requirements.txt
python -m nlp.download_model
python -m unittest discover -s nlp/tests -v
python -m nlp.cli
```

Use Python 3.11 (64-bit); Python 3.12 is also compatible with these candidate dependencies. If `py -3.11` isn't available, check `py -0p` and use `py -3.12` if installed. Use the existing environment instead if M1 already set up a compatible shared environment, or agree on a separate ignored local environment. CPU build avoids the large CUDA dependency download. Do not install GPU builds blindly. Keep a few GB of free disk space. On the CLI type ordinary text (Arabic or English) and `exit` when finished.

```cmd
python -m nlp.evaluate
```

The benchmark runs 64 synthetic examples (32 English, 32 Egyptian Arabic / Arabic), and records exact device/action accuracy, non-action false positives, wrong action proposals, warm p50/p95 latency and case results in `models/m2-nlp-mdeberta/evaluation.json`. No samples are real customer data. The set is a developer-authored smoke test, not a held-out generalization benchmark; expand it before choosing a model. All predictions are checked against the existing JSON Schema. The unit tests use injected scores, not the actual model. The benchmark needs the downloaded model and is the actual inference check.

## How it works

The model compares text with natural-language hypotheses for each allowed device/action pair and for status queries, unsupported operations, negation, ambiguity and multiple actions. It uses independent NLI entailment scores, not a hardcoded list of input phrases. The initial thresholds (0.70 top score, 0.15 margin, 0.60 non-action veto) are provisional and uncalibrated. Low or conflicting scores return `clarify`. The output uses `ai-intent.v1` (`intent`, `device_id`, empty `parameters`, `confidence`, `needs_confirmation`, `message`, `version`). `confidence` is an NLI score, not a calibrated probability of correct execution. Unlock and disarm are flagged for confirmation; role checks and all real dispatch must be handled by M1's trusted backend. Even a confident prediction is not sufficient for automatic actuation. Negation, ambiguity, and compound-command classifiers can make mistakes; none of this experiment sends a command. Read-only status questions do not have an action in the current intent schema; they produce no action here. The Flutter demo still handles sample status questions independently. Garage actions mean parking indicator only, not a garage door, and live mode enforcement belongs to the trusted backend/firmware.

## Next gate
Review actual accuracy, false-action examples, latency, CPU/RAM/VRAM and offline behavior with M1/M6. Once accepted, update the shared local model registry with the approved revision and actual hardware/runtime evidence without overwriting M1's records. Then integrate with M1's authenticated `/assistant/interpret` implementation. Keep actual dispatch and sensitive confirmation separate. Do not commit models, weights, evaluation outputs or .venv. No FastAPI app or Flutter networking is included yet.
