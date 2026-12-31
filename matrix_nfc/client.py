"""Small blocking client. Keep calls off an audio capture thread."""
import json
import socket
from . import protocol

DEFAULT_PATH = "/run/matrix-nfc/reader.sock"
ERRORS = {cls.__name__: cls for cls in protocol.NFCError.__subclasses__()}


class Client:
    def __init__(self, path=DEFAULT_PATH):
        self.path = str(path)

    def _request(self, op, **fields):
        raw = json.dumps(dict(op=op, **fields), allow_nan=False).encode() + b"\n"
        if len(raw) > 4096:
            raise ValueError("Request too large")
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
                sock.settimeout(10.)
                sock.connect(self.path)
                sock.sendall(raw)
                with sock.makefile("rb") as stream:
                    reply = json.loads(stream.readline(8192))
        except (OSError, ValueError) as exc:
            raise protocol.TransportError(f"No valid reply to {op}: {exc}") from exc
        if "error" in reply:
            raise ERRORS.get(reply["error"], protocol.NFCError)(reply["message"])
        return reply["result"]

    def status(self):
        return self._request("status")

    def next_event(self, session, after, timeout=2.):
        return self._request("next", session=session, after=after, timeout=timeout)

    def events(self, stop=None, *, cursor=None):
        """Follow future events. Pass a status snapshot or prior event to resume."""
        pos = self.status() if cursor is None else cursor
        while stop is None or not stop.is_set():
            event = self.next_event(pos["session"], pos["seq"], 1.)
            if event is not None:
                pos = event
                yield event

    def info(self, card):
        return self._request("info", uid=card["uid"], presentation=card["presentation"])

    def read_text(self, card):
        return self._request("read", uid=card["uid"], presentation=card["presentation"])

    def write_text(self, card, text):
        protocol.text_record(text)  # reject invalid sizes before sending
        return self._request("write", uid=card["uid"], presentation=card["presentation"], text=text)
