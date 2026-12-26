"""PN512 Type A and conservative NFC Forum Type 2 text storage. Python 3.10+."""
from dataclasses import dataclass
import time


class NFCError(Exception):
    """Base class for reader and card exceptions."""


class NoCard(NFCError):
    pass


class TransportError(NFCError):
    pass


class ProtocolError(NFCError):
    pass


class UnsupportedCard(NFCError):
    pass


class UnsafeWrite(NFCError):
    pass


class VerificationError(NFCError):
    pass


def crc_a(data):
    v = 0x6363
    for octet in data:
        v ^= octet
        for _ in range(8):
            v = (v >> 1) ^ (0x8408 if v & 1 else 0)
    return v.to_bytes(2, "little")


@dataclass(frozen=True)
class Card:
    uid: str
    atqa: bytes
    sak: int


class PN512:
    """Single owner. bus has read(reg), write(reg, byte) and reset()."""

    def __init__(self, bus):
        self.bus = bus
        self.rd = bus.read
        self.wr = bus.write

    def initialize(self):
        self.bus.reset()
        if self.rd(0x37) not in (0x80, 0x82):
            raise TransportError("No PN512 version")
        for r, v in ((1, 0), (20, 128), (12, 16), (17, 13),
                     (18, 0), (19, 0), (21, 64), (38, 72)):
            self.wr(r, v)
        if not self.rd(12) & 16 or self.rd(17) != 13:
            raise TransportError("Reader initialization mismatch")

    def off(self):
        self.wr(1, 0)
        self.wr(20, 128)

    def frame(self, data, length, *, bits=0, crc=True, ack=False):
        data = bytes(data)
        if crc:
            data += crc_a(data)
        if not 1 <= len(data) <= 64:
            raise ProtocolError("Invalid FIFO size")
        wr, rd = self.wr, self.rd
        wr(1, 0)
        wr(4, 127)
        wr(10, 128)
        for b in data:
            wr(9, b)
        wr(13, bits)
        wr(1, 12)
        try:
            wr(13, 128 | bits)
            limit = time.monotonic() + (0.030 if ack else 0.011)
            while True:
                irq = rd(4)
                if irq & 0x22 or time.monotonic() >= limit:
                    break
                time.sleep(0.0006)
            err = rd(6)
            size = rd(10) & 127
            tail = rd(12) & 7
            if err or irq & 2:
                raise ProtocolError(f"PN512 error {err:02x}, IRQ {irq:02x}")
            if not irq & 32:
                if bits == 7 and irq & 64 and size == 0:
                    raise NoCard("No Type A reply")
                raise ProtocolError(f"RF timeout, IRQ {irq:02x}")
            if size > 64:
                raise ProtocolError("Invalid receive size")
            reply = bytes(rd(9) for _ in range(size))
        finally:
            wr(1, 0)
        if ack:
            if size != 1 or tail != 4 or reply[0] & 15 != 10:
                raise VerificationError("No Type 2 write ACK")
            return
        if tail or size != length + 2 * int(crc):
            raise ProtocolError(f"Unexpected frame of {size} bytes with {tail} trailing bits")
        if crc and reply[-2:] != crc_a(reply[:-2]):
            raise ProtocolError("Bad CRC-A")
        return reply[:length]

    def select(self):
        self.off()
        time.sleep(0.012)
        self.wr(20, 131)
        time.sleep(0.008)
        atqa = self.frame([0x52], 2, bits=7, crc=False)
        uid = b""
        for sel in (0x93, 0x95, 0x97):
            b = self.frame([sel, 32], 5, crc=False)
            if b[4] != b[0] ^ b[1] ^ b[2] ^ b[3]:
                raise ProtocolError("UID checksum failed")
            sak, = self.frame(bytes([sel, 112]) + b, 1)
            if not sak & 4:
                return Card((uid + b[:4]).hex(), atqa, sak)
            if b[0] != 0x88:
                raise ProtocolError("Cascade marker missing")
            uid += b[1:4]
        raise ProtocolError("Too many UID levels")


# Exact GET_VERSION reply -> (name, dynamic lock page, CC size byte)
MODELS = {
    bytes.fromhex("0004040201000f03"): ("NTAG213", 40, 0x12),
    bytes.fromhex("0004040201001103"): ("NTAG215", 130, 0x3e),
    bytes.fromhex("0004040201001303"): ("NTAG216", 226, 0x6d),
}


def text_record(text):
    if not isinstance(text, str):
        raise TypeError("Expected Unicode text")
    if not text:
        return bytes.fromhex("0300fe00")
    payload = b"\x02en" + text.encode("utf-8")
    if len(payload) + 4 > 254:
        raise UnsafeWrite("Short text format allows at most 247 UTF-8 bytes")
    record = bytes((0xd1, 1, len(payload))) + b"T" + payload
    encoded = bytes((3, len(record))) + record + b"\xfe"
    return encoded + bytes(-len(encoded) % 4)


def decode_text(data):
    if not any(data) or data == b"\xfe" + bytes(len(data) - 1):
        return ""
    if data[:2] == b"\x03\x00" and data[2] in (0, 254) and not any(data[3:]):
        return ""
    if data[0] != 3 or not 7 <= data[1] <= 254:
        raise UnsupportedCard("Not an empty tag or a supported NDEF text record")
    n = data[1]
    if data[2:9] != bytes((209, 1, n - 4)) + b"T\x02en":
        raise UnsupportedCard("Unrecognized NDEF format")
    try:
        text = data[9:2+n].decode("utf-8")
    except UnicodeError as exc:
        raise UnsupportedCard("Invalid UTF-8") from exc
    if text_record(text).ljust(len(data), b"\0") != data:
        raise UnsupportedCard("Additional or malformed data, leaving card untouched")
    return text


class Type2:
    """Scoped to one selected card. Reselect by UID before every operation."""

    def __init__(self, reader, uid):
        self.reader = reader
        self.uid = uid
        self._open()

    def _open(self):
        # Retry only a read-only RF exchange. A different UID, an absent
        # card, transport errors and protection failures stop immediately.
        for attempt in range(3):
            try:
                return self._select_and_check()
            except ProtocolError:
                if attempt == 2:
                    raise

    def _select_and_check(self):
        r = self.reader
        card = r.select()
        if card.uid != self.uid:
            raise UnsafeWrite("Card changed")
        if len(card.uid) != 14 or card.sak or card.atqa != b"\x44\x00":
            raise UnsupportedCard("Not a supported Type 2 tag")
        version = r.frame([96], 8)
        if version not in MODELS:
            raise UnsupportedCard("Unsupported GET_VERSION")
        self.model, self.lock_page, cc = MODELS[version]
        self.capacity = cc * 8
        h = r.frame([48, 0], 16)
        if (h[:3] + h[4:8]).hex() != self.uid or h[0] != 4:
            raise UnsupportedCard("Unexpected manufacturer or UID")
        if h[12:15] != bytes((225, 16, cc)):
            raise UnsupportedCard("Incompatible Capability Container")
        cfg = r.frame([48, self.lock_page - 1], 16)
        self.writable = (h[10:12] == bytes(2) and h[15] == 0 and
                         cfg[4:7] == bytes(3) and cfg[11] == 255 and
                         not cfg[8] & 0xc0 and not cfg[12] & 0xd0)

    def raw(self):
        # An intermittent FAST_READ timeout was observed on the live
        # NTAG215. Discard any partial snapshot before full reselection.
        for attempt in range(3):
            try:
                return self._snapshot()
            except ProtocolError:
                if attempt == 2:
                    raise
                self._open()

    def _snapshot(self):
        out = bytearray()
        for start in range(4, self.lock_page, 12):
            end = min(start + 11, self.lock_page - 1)
            out.extend(self.reader.frame([58, start, end], 4 * (end - start + 1)))
        return bytes(out)

    def read_text(self):
        return decode_text(self.raw())

    def _page(self, p, value):
        if (not self.writable or not 4 <= p < min(self.lock_page, 4 + self.capacity // 4)
                or len(value) != 4):
            raise UnsafeWrite("Write outside approved NDEF user pages")
        self.reader.frame(bytes((162, p)) + value, 0, ack=True)

    def write_text(self, text):
        new = text_record(text)
        self._open()
        if not self.writable or len(new) > self.capacity:
            raise UnsafeWrite("Locked, protected, mirrored or insufficient capacity")
        old = self.raw()
        decode_text(old)
        target = new.ljust(len(old), b"\0")
        if old == target:
            return text
        # Mark NDEF empty before changing payload. Commit length last.
        empty = text_record("")
        if old[:4] != empty:
            self._page(4, empty)
        for pos in range(4, self.capacity, 4):
            if old[pos:pos+4] != target[pos:pos+4]:
                self._page(4 + pos // 4, target[pos:pos+4])
        if target[:4] != empty:
            self._page(4, target[:4])
        self._open()
        if not self.writable or self.raw() != target:
            raise VerificationError("Readback differed after fresh selection")
        return text
