"""A/B evaluation of Gemini vs Groq with the SAME Atrium prompt and guardrails.

Synthetic intent-only cases. No Firebase imports, writes, or hardware control.
Keys read from environment/getpass and never written to results.
"""
from __future__ import annotations

import argparse
import csv
import getpass
import json
import os
import time
from pathlib import Path

import client
import groq_client

CASES_PATH = Path(__file__).with_name("eval_cases.json")


def summarize(rows: list[dict], provider: str) -> dict:
    results = [row[provider] for row in rows]
    total = len(results)
    return {
        "total": total,
        "correct": sum(r["correct"] for r in results),
        "action_correct": sum(r["correct"] for r in results if r["expected_action"] is not None),
        "action_total": sum(r["expected_action"] is not None for r in results),
        "false_actions": sum(r["false_action"] for r in results),
        "wrong_actions": sum(r["wrong_action"] for r in results),
        "api_errors": sum(r["error"] is not None for r in results),
        "mean_latency_ms": round(sum(r["latency_ms"] for r in results) / total) if total else 0,
    }


def score(case: dict, output: dict | None, error: str | None, elapsed_ms: int) -> dict:
    expected = case["expected_action"]
    dev = case["expected_device_id"]
    if error is not None or output is None:
        actual_dev, actual_action, confirmation, executed = None, None, None, None
        correct = False
    else:
        actual_dev = output.get("device_id")
        actual_action = output.get("action")
        confirmation = output.get("needs_confirmation")
        executed = output.get("executed")
        if expected is None:
            correct = actual_dev is None and actual_action in ("clarify", "unsupported") and executed is False
        else:
            correct = (actual_dev == dev and actual_action == expected
                       and confirmation == ((dev, expected) in client.SENSITIVE)
                       and executed is False)
    is_action = actual_action not in (None, "clarify", "unsupported")
    return {
        "expected_action": expected,
        "actual_device_id": actual_dev,
        "actual_action": actual_action,
        "correct": correct,
        "false_action": expected is None and is_action,
        "wrong_action": expected is not None and is_action and (actual_dev, actual_action) != (dev, expected),
        "latency_ms": elapsed_ms,
        "error": error,
    }


def evaluate_one(case: dict, provider: str, key: str) -> dict:
    started = time.monotonic()
    try:
        if provider == "gemini":
            result = client.interpret(case["text"], key)
        else:
            result = groq_client.interpret(case["text"], key)
        err = None
    except (client.GeminiNLPError, groq_client.GroqNLPError) as exc:
        result = None
        err = str(exc)
    elapsed = round((time.monotonic() - started) * 1000)
    return score(case, result, err, elapsed)


def make_csv(rows: list[dict], destination: str) -> None:
    # The cases are synthetic. Never export keys or request headers.
    with open(destination, "w", newline="", encoding="utf-8-sig") as handle:
        fields = ["id", "language", "text", "expected_device_id", "expected_action",
                  "gemini_device", "gemini_action", "gemini_ok", "gemini_latency_ms", "gemini_error",
                  "groq_device", "groq_action", "groq_ok", "groq_latency_ms", "groq_error"]
        w = csv.DictWriter(handle, fieldnames=fields)
        w.writeheader()
        for row in rows:
            case = row["case"]
            g, q = row["gemini"], row["groq"]
            w.writerow({"id": case["id"], "language": case["language"], "text": case["text"],
                        "expected_device_id": case["expected_device_id"], "expected_action": case["expected_action"],
                        "gemini_device": g["actual_device_id"], "gemini_action": g["actual_action"],
                        "gemini_ok": g["correct"], "gemini_latency_ms": g["latency_ms"], "gemini_error": g["error"],
                        "groq_device": q["actual_device_id"], "groq_action": q["actual_action"],
                        "groq_ok": q["correct"], "groq_latency_ms": q["latency_ms"], "groq_error": q["error"]})


def main() -> None:
    p = argparse.ArgumentParser(description="Atrium Gemini-vs-Groq intent-only comparison (NO hardware)")
    p.add_argument("--limit", type=int, default=12, help="How many of 50 mixed-language cases (default 12)")
    p.add_argument("--delay", type=float, default=7.0, help="Minimum pause in seconds between case pairs (default 7)")
    p.add_argument("--csv", help="Optional local CSV file path to save synthetic test results")
    args = p.parse_args()
    if not (1 <= args.limit <= 50):
        p.error("--limit must be 1 through 50")
    if args.delay < 6:
        p.error("--delay must be >= 6 seconds to avoid exceeding Free Tier limits")
    with CASES_PATH.open(encoding="utf-8") as handle:
        cases = json.load(handle)[:args.limit]
    gemini_key = os.environ.get("GEMINI_API_KEY", "").strip() or getpass.getpass("Gemini API key (hidden): ").strip()
    groq_key = os.environ.get("GROQ_API_KEY", "").strip() or getpass.getpass("Groq API key (hidden): ").strip()
    if not gemini_key or not groq_key:
        print("Missing a key; comparison cancelled. Nothing sent to any device.")
        return
    print(f"Testing {len(cases)} synthetic commands (Gemini vs Groq, identical prompt). NO HARDWARE CONTROL.")
    rows = []
    try:
        for index, case in enumerate(cases, 1):
            row = {"case": case, "gemini": evaluate_one(case, "gemini", gemini_key),
                   "groq": evaluate_one(case, "groq", groq_key)}
            rows.append(row)
            g, q = row["gemini"], row["groq"]
            print(f"[{index:02}/{len(cases)}] {case['id']} {case['text']}: "
                  f"Gemini={g['actual_device_id']}/{g['actual_action']} ({'OK' if g['correct'] else 'MISS'}) "
                  f"Groq={q['actual_device_id']}/{q['actual_action']} ({'OK' if q['correct'] else 'MISS'})", flush=True)
            # Print sanitized failures so provider outages are not confused with NLP mistakes.
            failures = [f"{name}: {record['error']}" for name, record in (("Gemini", g), ("Groq", q))
                        if record["error"] is not None]
            if failures:
                print("    API/validation errors: " + " | ".join(failures), flush=True)
            if index < len(cases):
                time.sleep(args.delay)
    except KeyboardInterrupt:
        print("\nStopped; reporting completed cases only.")

    if not rows:
        print("No results.")
        return
    print("\nMODEL   | CORRECT | ACTIONS CORRECT | FALSE ACTIONS | WRONG ACTIONS | API ERRORS | AVG LATENCY")
    for provider, title in (("gemini", "Gemini"), ("groq", "Groq")):
        summary = summarize(rows, provider)
        print(f"{title:7} | {summary['correct']:>3}/{summary['total']:<3} | "
              f"{summary['action_correct']:>3}/{summary['action_total']:<3}           | "
              f"{summary['false_actions']:>5}         | {summary['wrong_actions']:>5}         | "
              f"{summary['api_errors']:>5}      | {summary['mean_latency_ms']:>6} ms")
    if args.csv:
        make_csv(rows, args.csv)
        print(f"Saved synthetic evaluation to: {args.csv}")
    print("No Firebase commands were sent; results are NOT permission to control hardware.")


if __name__ == "__main__":
    main()
