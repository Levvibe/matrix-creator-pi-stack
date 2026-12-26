"""Run as python3 -m matrix_nfc.daemon under systemd with a private RuntimeDirectory."""
import json
import os
from pathlib import Path
import signal
import socketserver
import threading

from .client import DEFAULT_PATH
from .protocol import NFCError, TransportError
from .scanner import Scanner


def dispatch(scanner, op, **fields):
    if op == "status":
        return scanner.status()
    if op == "next":
        return scanner.next_event(**fields)
    if op in ("info", "read", "write"):
        return scanner.operate(op, **fields)
    raise ValueError("Unknown operation")


class Handler(socketserver.StreamRequestHandler):
    def handle(self):
        self.request.settimeout(3)
        try:
            data = self.rfile.readline(4097)
            if len(data) > 4096 or not data.endswith(b"\n"):
                raise ValueError("Invalid request")
            result = dispatch(self.server.scanner, **json.loads(data))
            reply = dict(result=result)
        except NFCError as exc:
            reply = dict(error=type(exc).__name__, message=str(exc))
        except (ValueError, TypeError, RecursionError):
            reply = dict(error="NFCError", message="Invalid request")
        except OSError:
            return
        try:
            self.wfile.write(json.dumps(reply).encode() + b"\n")
        except OSError:
            pass  # a disconnect never retries a write


class Server(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    daemon_threads = False
    request_queue_size = 8

    def __init__(self, path, scanner):
        self.scanner = scanner
        self.slots = threading.BoundedSemaphore(8)
        super().__init__(str(path), Handler)

    def process_request(self, request, client_address):
        if not self.slots.acquire(blocking=False):
            self.shutdown_request(request)
            return
        try:
            super().process_request(request, client_address)
        except BaseException:
            self.slots.release()
            raise

    def process_request_thread(self, request, client_address):
        try:
            super().process_request_thread(request, client_address)
        finally:
            self.slots.release()


def main():
    os.umask(0o077)
    path = Path(DEFAULT_PATH)
    stop = threading.Event()
    for sig in (signal.SIGINT, signal.SIGTERM):
        signal.signal(sig, lambda *_: stop.set())
    with Scanner(latch=Path("/var/lib/matrix-nfc/occupied")) as scanner:
        # The kernel device is exclusive and systemd owns this private directory.
        if path.is_socket():
            path.unlink()
        with Server(path, scanner) as server:
            server.timeout = .25
            while not stop.is_set():
                if not scanner._thread.is_alive():
                    raise TransportError("Scanner exited")
                server.handle_request()
        path.unlink(missing_ok=True)


if __name__ == "__main__":
    main()
