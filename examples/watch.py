"""Display tag presentation events without logging card IDs or contents."""
from matrix_nfc import Client


def main():
    client = Client()
    status = client.status()
    if not status["ready"] or status["fault"]:
        raise SystemExit("NFC scanner is not ready. Check the systemd journal.")
    print("Reader ready. Tag already present:", bool(status["current"]), flush=True)
    for event in client.events(cursor=status):
        print(event["kind"], flush=True)


if __name__ == "__main__":
    main()
