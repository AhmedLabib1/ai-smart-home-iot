import argparse
import json
import sys
import time
from .intent import interpret
from .model import LocalNli


def main():
    parser = argparse.ArgumentParser(description='Run the local candidate intent model (no command dispatch).')
    parser.add_argument('text', nargs='*', help='Omit to start an interactive prompt')
    parser.add_argument('--device', choices=['cpu', 'cuda'], default='cpu')
    parser.add_argument('--batch-size', type=int, default=4)
    args = parser.parse_args()
    if hasattr(sys.stdout, 'reconfigure'):
        sys.stdout.reconfigure(encoding='utf-8')
    print('Loading local NLI model...', flush=True)
    model = LocalNli(device=args.device, batch_size=args.batch_size)
    print(f'Loaded revision {model.revision} on {model.device}. No hardware connection.')

    def run(text):
        start = time.perf_counter()
        result = interpret(text, model.score)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        print(f'Inference: {(time.perf_counter() - start) * 1000:.0f} ms')

    if args.text:
        run(' '.join(args.text))
        return
    while True:
        try:
            text = input('\nCommand (type exit to quit): ').strip()
            if text.lower() == 'exit':
                return
            if text:
                run(text)
        except (KeyboardInterrupt, EOFError):
            return
        except ValueError as exc:
            print(exc)


if __name__ == '__main__':
    main()
