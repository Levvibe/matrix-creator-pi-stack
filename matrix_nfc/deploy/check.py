"""Check the scanner, with an optional test of the idle audio device."""
import argparse
from pathlib import Path
import subprocess

from matrix_nfc import Client


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--audio", action="store_true")
    args = parser.parse_args()
    status = Client().status()
    if not status["ready"] or status["fault"]:
        raise SystemExit("PN512 scanner is not ready.")
    print("PN512 ready. Card present:", bool(status["current"]))
    if args.audio:
        subprocess.run(["python3", "-B", str(Path(__file__).with_name("audio.py"))], check=True)


if __name__ == "__main__":
    main()
