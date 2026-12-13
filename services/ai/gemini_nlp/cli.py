"""Interactive Gemini NLP test CLI. Read-only; never sends Firebase commands."""

import getpass
import json
import os

from client import GeminiNLPError, MODEL, interpret


def main() -> None:
    print(f"Atrium NLP (Gemini: {MODEL}) — intent-only / NO hardware control")
    key = os.environ.get("GEMINI_API_KEY", "").strip()
    if not key:
        key = getpass.getpass("Gemini API key (hidden; not saved): ").strip()
    if not key:
        print("No key entered. Exiting.")
        return
    print("Type a short Arabic or English command; 'exit' ends the test.")
    while True:
        try:
            utterance = input("Command> ").strip()
        except (EOFError, KeyboardInterrupt):
            print()
            break
        if utterance.casefold() in {"exit", "quit"}:
            break
        try:
            print(json.dumps(interpret(utterance, key), ensure_ascii=False, indent=2))
        except GeminiNLPError as exc:
            print(f"NO ACTION — {exc}")


if __name__ == "__main__":
    main()
