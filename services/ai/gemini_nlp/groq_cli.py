"""Interactive Qwen/Groq NLP test. It NEVER sends commands to hardware."""
import getpass
import json
import os

from groq_client import GroqNLPError, MODEL, interpret


def main() -> None:
    print(f"Atrium NLP (Groq: {MODEL}) - intent-only / NO hardware control")
    key = os.environ.get("GROQ_API_KEY", "").strip()
    if not key:
        key = getpass.getpass("Groq API key (hidden; not saved): ").strip()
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
        except GroqNLPError as exc:
            print(f"NO ACTION - {exc}")


if __name__ == "__main__":
    main()
