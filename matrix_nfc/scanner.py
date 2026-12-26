"""Single-owner scanner. All PN512 access is serialized here."""
from collections import deque
from threading import Condition, Event, RLock, Thread
import time
from uuid import uuid4

from .protocol import (NoCard, NFCError, PN512, ProtocolError, TransportError,
                       Type2, UnsafeWrite)


class Scanner:
    def __init__(self, radio=None, interval=.20, *, latch=None):
        if not .10 <= interval <= 1:
            raise ValueError("Polling interval must be 0.10 to 1.00 seconds")
        self.radio = radio
        self.interval = interval
        self._gate = RLock()
        self._changed = Condition()
        self._stop = Event()
        self._history = deque(maxlen=64)
        self._epoch = uuid4().hex
        self._seq = 0
        self._held = None
        # Persist only occupancy. Never put a card ID or content on disk.
        self._latch = latch
        self._inhibit = latch is not None and latch.exists()
        self._lost = 0
        self._first_miss = 0.
        self._fault = None
        self._ready = False
        self._thread = None

    def __enter__(self):
        if self._thread or self._stop.is_set():
            raise RuntimeError("Use a new scanner per session")
        if self.radio is None:
            from .bridge import Bridge
            self.radio = PN512(Bridge())
        try:
            self.radio.initialize()
            self._ready = True
            self._thread = Thread(target=self._run, daemon=True, name="matrix-nfc")
            self._thread.start()
        except BaseException:
            self.radio.bus.close()
            raise
        return self

    def __exit__(self, *_):
        self._stop.set()
        with self._changed:
            self._changed.notify_all()
        self._thread.join()
        with self._gate:
            self._ready = False
            self.radio.bus.close()

    def _emit(self, kind, **fields):
        with self._changed:
            self._seq += 1
            self._history.append(dict(kind=kind, seq=self._seq, session=self._epoch,
                                      timestamp=time.monotonic(), **fields))
            self._changed.notify_all()

    def _sample(self, card, now):
        if card is None:
            if self._held or self._inhibit:
                if not self._lost:
                    self._first_miss = now
                self._lost += 1
                if self._lost >= 4 and now - self._first_miss >= .55:
                    if self._latch is not None:
                        self._latch.unlink(missing_ok=True)
                    self._inhibit = False
                    if self._held:
                        self._emit("removed", **self._held)
                    self._held = None
            return
        self._lost = 0
        if self._held:
            # Even a different UID cannot rearm without actual no-card polls.
            if self._held["uid"] != card.uid:
                raise ProtocolError("Different UID without a clear field")
            return
        self._held = dict(uid=card.uid, sak=card.sak, atqa=card.atqa.hex(),
                          presentation=uuid4().hex)
        if not self._inhibit:
            if self._latch is not None:
                self._latch.touch(mode=0o600)
            self._emit("detected", **self._held)

    def _faulted(self, exc):
        self._lost = 0
        if isinstance(exc, TransportError):
            self._ready = False
        detail = dict(error=type(exc).__name__, message=str(exc))
        if self._fault != detail:
            self._fault = detail
            self._emit("error", **detail)

    def _poll(self):
        with self._gate:
            try:
                if not self._ready:
                    self.radio.initialize()
                    self._ready = True
                try:
                    card = self.radio.select()
                except NoCard:
                    card = None
                finally:
                    self.radio.off()
                self._sample(card, time.monotonic())
                if self._fault:
                    self._fault = None
                    self._emit("recovered")
            except NFCError as exc:
                self._faulted(exc)

    def _run(self):
        try:
            while not self._stop.is_set():
                self._poll()
                self._stop.wait(self.interval if self._ready else 1.)
        except Exception as exc:
            with self._gate:
                self._faulted(TransportError(f"Scanner stopped: {type(exc).__name__}"))
            self._stop.set()
            with self._changed:
                self._changed.notify_all()

    def status(self):
        with self._gate:
            return dict(session=self._epoch, seq=self._seq,
                        ready=self._ready and not self._stop.is_set(),
                        current=dict(self._held) if self._held else None,
                        fault=dict(self._fault) if self._fault else None)

    def next_event(self, session, after, timeout=2.):
        if type(after) is not int or not 0 <= timeout <= 5:
            raise ValueError("Invalid event cursor or timeout")
        with self._changed:
            if session != self._epoch or after > self._seq or after < 0:
                raise TransportError("Session changed, resubscribe")
            self._changed.wait_for(lambda: self._seq > after or self._stop.is_set(), timeout)
            if self._stop.is_set():
                raise TransportError("Scanner offline")
            if self._seq - after > len(self._history):
                raise TransportError("Event history expired, resubscribe")
            if self._seq > after:
                return dict(self._history[after - self._seq])

    def operate(self, op, uid, presentation, text=None):
        with self._gate:
            if not self._ready or self._stop.is_set():
                raise TransportError("Scanner unavailable")
            if (not self._held or self._held["uid"] != uid or
                    self._held["presentation"] != presentation):
                raise UnsafeWrite("Stale or missing presentation")
            if self._lost or self._fault:
                raise NoCard("Waiting for a stable card")
            try:
                try:
                    tag = Type2(self.radio, uid)
                    if op == "info":
                        return dict(model=tag.model, writable=tag.writable,
                                    capacity=tag.capacity, max_text_bytes=min(247, tag.capacity-10))
                    if op == "read":
                        return tag.read_text()
                    if op == "write":
                        return tag.write_text(text)
                    raise ValueError("Unknown operation")
                finally:
                    self.radio.off()
            except TransportError as exc:
                self._faulted(exc)
                raise
