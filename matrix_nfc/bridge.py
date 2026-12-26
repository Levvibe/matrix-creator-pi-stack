"""Linux transport for the combined FPGA. No raw spidev or GPIO fallback."""
import os
import time

from .protocol import TransportError


class Bridge:
    def __init__(self, path="/dev/matrix-nfc"):
        import fcntl
        self._call = fcntl.ioctl
        try:
            self.fd = os.open(path, os.O_RDWR | os.O_CLOEXEC)
        except OSError as exc:
            raise TransportError(f"Cannot open combined firmware bridge: {exc}") from exc
        self.sequence = None

    def close(self):
        if self.fd is not None:
            fd, self.fd = self.fd, None
            os.close(fd)  # kernel release disables PN512

    def _io(self, code, word=0):
        if self.fd is None:
            raise TransportError("Reader closed")
        try:
            return self._call(self.fd, 0x4e00 | code, word)
        except OSError as exc:
            raise TransportError(str(exc)) from exc

    def reset(self):
        self.sequence = None
        self._io(4, 0xde00)
        time.sleep(.010)
        self._io(4, 0xac01)
        time.sleep(.050)
        status = self._io(2)
        if status & 0xe7 != 2:
            raise TransportError("Unexpected bridge status after reset")
        self.sequence = status >> 8

    def _exchange(self, word):
        if self.sequence is None:
            raise TransportError("Hardware reset required")
        expected = (self.sequence + 1) & 255
        self.sequence = None  # never retry a command with uncertain outcome
        self._io(5, word)
        end = time.monotonic() + .010
        while True:
            status = self._io(2)
            if status & 0xe6 != 2:
                raise TransportError(f"Power loss, overrun or invalid status {status:04x}")
            if not status & 1:
                break
            if time.monotonic() >= end:
                raise TransportError("PN512 bridge timed out")
            time.sleep(.00005)
        if status >> 8 != expected:
            raise TransportError("Unexpected command count")
        result = self._io(3)
        if result >> 8 != expected:
            raise TransportError("Stale bridge response")
        self.sequence = expected
        return result & 255

    def read(self, reg):
        if not 0 <= reg <= 63:
            raise ValueError("Invalid PN512 register")
        return self._exchange(0x8000 | (reg << 9))

    def write(self, reg, byte):
        if not (0 <= reg <= 63 and 0 <= byte <= 255):
            raise ValueError("Invalid PN512 register or byte")
        self._exchange((reg << 9) | byte)
