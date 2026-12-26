"""Start the normal MATRIX NFC daemon with the case-tested receive gain."""
from matrix_nfc import daemon, scanner
from matrix_nfc.protocol import PN512, TransportError


class CaseReceiver(PN512):
    def initialize(self):
        super().initialize()
        rf_config = 0x26
        gain_mask = 0x70
        value = (self.rd(rf_config) & ~gain_mask) | gain_mask
        self.wr(rf_config, value)
        if self.rd(rf_config) != value:
            raise TransportError("PN512 receive gain readback mismatch")
        print("PN512 receive gain readback verified at 48 dB.", flush=True)


def main():
    scanner.PN512 = CaseReceiver
    daemon.main()


if __name__ == "__main__":
    main()
