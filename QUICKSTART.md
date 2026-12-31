# Quick start

Use a spare SD card, a MATRIX Creator and a Raspberry Pi 3 Model B Rev 1.2 with 32-bit Raspberry Pi OS Bookworm and kernel 6.12.62+rpt-rpi-v7. For a clean stock setup, follow the [step-by-step stock guide](STOCK-SETUP.md). The installer has passed offline build and rollback checks; verify your fresh-card setup before relying on it. [Compatibility and validation](COMPATIBILITY.md)

If your stock setup already works, run:

```sh
bash setup.sh verify-release
sudo bash setup.sh hardware-check
bash setup.sh preflight
```

If preflight passes, the [NFC install guide](INSTALL.md) walks through a temporary trial, rollback and optional permanent startup. Current NFC guards require the original verified initializer as well as the matching FPGA and driver ABI. Use a spare owned NTAG215 for read/write verification. Verify one detect event while held, one removal event, and a new event when presented again. Repeat after reboot and verify audio, LEDs and sensors before and after rolling back.
