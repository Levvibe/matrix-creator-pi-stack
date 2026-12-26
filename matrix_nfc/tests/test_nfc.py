"""Offline regression suite. No hardware, tag or Jarvis access."""
from pathlib import Path
import tempfile
import threading
import time
import unittest

from matrix_nfc import (Client, NoCard, ProtocolError, TransportError, UnsafeWrite,
                        UnsupportedCard, VerificationError)
from matrix_nfc.bridge import Bridge
from matrix_nfc.daemon import Server
from matrix_nfc.protocol import (Card, MODELS, Type2, crc_a, decode_text, text_record)
from matrix_nfc.scanner import Scanner


class Tag:
    def __init__(self, idx=1):
        self.version = list(MODELS)[idx]
        name, self.lock, cc = MODELS[self.version]
        self.card = Card("04010203040506", b"\x44\0", 0)
        self.mem = bytearray(4 * (self.lock + 4))
        self.mem[:8] = bytes.fromhex("0401020003040506")
        self.mem[12:16] = bytes((225, 16, cc, 0))
        self.mem[16:20] = text_record("")
        self.mem[self.lock*4+7] = 255
        self.seen = []
        self.broken = False
        self.fail = False
        self.bus = self
        self.closed = False

    def initialize(self):
        pass

    def close(self):
        self.closed = True

    def off(self):
        pass

    def select(self):
        if not self.card:
            raise NoCard()
        return self.card

    def frame(self, data, length, *, ack=False):
        if data[0] == 96:
            return self.version
        i = data[1] * 4
        if data[0] in (48, 58):
            if data[0] == 58:
                assert length == (data[2] - data[1] + 1) * 4
            return bytes(self.mem[i:i+length])
        assert ack and data[0] == 162 and 4 <= data[1] < self.lock
        self.seen.append(data[1])
        if self.fail and len(self.seen) == 2:
            raise ProtocolError("Lost card")
        if not self.broken:
            self.mem[i:i+4] = data[2:]


class Storage(unittest.TestCase):
    def test_read_retry_reselects_and_never_replays_write(self):
        r = Tag()
        frame = r.frame
        calls = []
        def intermittent(data, length, **kw):
            if data[0] == 58:
                calls.append(data[1])
                if len(calls) == 2:
                    raise ProtocolError("FAST_READ timeout")
            return frame(data, length, **kw)
        r.frame = intermittent
        t = Type2(r, r.card.uid)
        self.assertEqual(t.read_text(), "")
        self.assertEqual(calls[:3], [4, 16, 4])
        self.assertEqual(r.seen, [])
        def switched(data, length, **kw):
            if data[0] == 58:
                r.card = Card("04111111111111", b"\x44\0", 0)
                raise ProtocolError("lost reply")
            return frame(data, length, **kw)
        r.frame = switched
        with self.assertRaises(UnsafeWrite):
            t.write_text("should fail")
        self.assertEqual(r.seen, [])

    def test_all_geometries(self):
        for i in range(3):
            radio = Tag(i)
            tag = Type2(radio, radio.card.uid)
            before = bytes(radio.mem)
            self.assertTrue(tag.writable)
            self.assertEqual(tag.read_text(), "")
            text = "x" * min(tag.capacity - 10, 247)
            for value in (text, "hello 🌍", "x", ""):
                self.assertEqual(tag.write_text(value), value)
                self.assertEqual(tag.read_text(), value)
                count = len(radio.seen)
                tag.write_text(value)
                self.assertEqual(len(radio.seen), count)
            self.assertEqual(before, radio.mem)
            self.assertLess(max(radio.seen), 4 + tag.capacity//4)
            with self.assertRaises(UnsafeWrite):
                tag.write_text(text + "x")

    def test_crc(self):
        self.assertEqual(crc_a(bytes.fromhex("3000")).hex(), "02a8")

    def test_protection(self):
        for idx, value in ((10, 1), (11, 1), (15, 15), (520, 1), (522, 1),
                           (524, 64), (527, 4), (528, 64), (528, 16)):
            radio = Tag()
            radio.mem[idx] = value
            with self.assertRaises(UnsafeWrite):
                Type2(radio, radio.card.uid).write_text("test")
            self.assertFalse(radio.seen)

    def test_exclusions(self):
        r = Tag()
        tag = Type2(r, r.card.uid)
        for p in (0, 1, 2, 3, 128, 129, 130, 131, 132, 133, 134, -1, 255):
            with self.assertRaises(UnsafeWrite):
                tag._page(p, bytes(4))
        with self.assertRaises(UnsafeWrite):
            Type2(r, "04000000000000")
        r.mem[51] = 1
        with self.assertRaises(UnsupportedCard):
            tag.write_text("test")
        r.version = bytes(8)
        with self.assertRaises(UnsupportedCard):
            Type2(r, r.card.uid)
        self.assertFalse(r.seen)

    def test_interruption_does_not_retry(self):
        r = Tag()
        tag = Type2(r, r.card.uid)
        r.fail = True
        with self.assertRaises(ProtocolError):
            tag.write_text("nonempty")
        self.assertEqual(r.seen, [5, 6])
        self.assertEqual(bytes(r.mem[16:20]), text_record(""))
        with self.assertRaises(UnsupportedCard):
            tag.write_text("do not overwrite partial data")
        self.assertEqual(len(r.seen), 2)
        r = Tag()
        r.broken = True
        with self.assertRaises(VerificationError):
            Type2(r, r.card.uid).write_text("test")


class Transport(unittest.TestCase):
    def bridge(self, words):
        b = Bridge.__new__(Bridge)
        b.sequence = 255
        b.sent = []
        def call(code, word=0):
            b.sent.append((code, word))
            if code != 5:
                return words.pop(0)
        b._io = call
        return b

    def test_busy_and_wrap(self):
        b = self.bridge([0xff03, 2, 0x82, 0x0102, 0x0100])
        self.assertEqual(b.read(55), 130)
        b.write(11, 12)
        self.assertEqual(b.sent[0], (5, 0xee00))
        self.assertEqual(b.sent[4], (5, 0x160c))

    def test_stale_or_overrun(self):
        for words in ([0], [6], [0xff02], [2, 0xff82], [0xffff]):
            b = self.bridge(words)
            for _ in range(2):
                with self.assertRaises(TransportError):
                    b.read(55)
            self.assertEqual(b.sent.count((5, 0xee00)), 1)


class Events(unittest.TestCase):
    def test_held_across_restart(self):
        with tempfile.TemporaryDirectory() as tmp:
            latch = Path(tmp) / "occupied"
            card = Tag().card
            s = Scanner(latch=latch)
            s._sample(card, 0)
            self.assertEqual(s.status()["seq"], 1)
            self.assertEqual(latch.read_bytes(), b"")
            restarted = Scanner(latch=latch)
            restarted._sample(card, 1)
            self.assertEqual(restarted.status()["seq"], 0)
            for i in range(4):
                restarted._sample(None, 2 + i)
            self.assertFalse(latch.exists())
            restarted._sample(card, 6)
            self.assertEqual([e["kind"] for e in restarted._history], ["removed", "detected"])

    def test_one_per_presentation(self):
        s = Scanner()
        card = Tag().card
        for i in range(100):
            s._sample(card, i)
        self.assertEqual(s.status()["seq"], 1)
        initial = s.status()["current"]
        for i in range(3):
            s._sample(None, 101 + i)
        s._faulted(TransportError("reader reset"))
        s._sample(None, 110)
        s._sample(card, 111)
        self.assertEqual(initial, s.status()["current"])
        with self.assertRaises(ProtocolError):
            s._sample(Card("abcd", b"", 0), 112)
        for i in range(4):
            s._sample(None, 113 + i * .2)
        self.assertIsNone(s.status()["current"])
        s._sample(card, 115)
        self.assertNotEqual(initial, s.status()["current"])
        self.assertEqual([x["kind"] for x in s._history],
                         ["detected", "error", "removed", "detected"])

    def test_socket_and_thread(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "test.sock"
            radio = Tag()
            card, radio.card = radio.card, None
            with Scanner(radio, .1) as s, Server(path, s) as server:
                thread = threading.Thread(target=server.serve_forever, args=(.02,))
                thread.start()
                try:
                    client = Client(path)
                    start = client.status()
                    radio.card = card
                    events = client.events(cursor=start)
                    e = client.next_event(start["session"], 0, 2)
                    self.assertEqual(e["kind"], "detected")
                    self.assertEqual(next(events), e)
                    self.assertEqual(client.info(e)["model"], "NTAG215")
                    for text in ("hello", "rewrite", ""):
                        self.assertEqual(client.write_text(e, text), text)
                        self.assertEqual(client.read_text(e), text)
                    self.assertIsNone(client.next_event(e["session"], e["seq"], .25))
                    radio.card = None
                    removed = client.next_event(e["session"], e["seq"], 2)
                    self.assertEqual(removed["kind"], "removed")
                    radio.card = card
                    fresh = client.next_event(removed["session"], removed["seq"], 2)
                    self.assertEqual(fresh["kind"], "detected")
                    with self.assertRaises(UnsafeWrite):
                        client.write_text(e, "stale")
                    with self.assertRaises(TransportError):
                        client.next_event("wrong", 0)
                finally:
                    server.shutdown()
                    thread.join()
            self.assertTrue(radio.closed)


if __name__ == "__main__":
    unittest.main()
