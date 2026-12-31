# MATRIX Creator Raspberry Pi stack

Set up the MATRIX Creator's original Raspberry Pi hardware support, verify the microphone array, Everloop and sensors, and optionally enable the onboard PN512 NFC reader. The stock drivers and HAL are maintained upstream. This repository pins those source references and includes the combined FPGA release and PN512 driver that were developed for this project.

> **Standalone setup preview:** [Fresh-install quickstart and health checks](QUICKSTART.md). The existing NFC release requires an exact stock installation; a clean system is not yet fully reproduced.

1. Follow [stock setup and compatibility](STOCK-SETUP.md) to prepare a working Creator installation. Use the [hardware check](examples/hardware-check.sh) before trying NFC.
2. Follow [NFC installation](INSTALL.md) for a temporary test that restores the stock image afterward. Enable NFC at boot only after the test passes.
3. See [firmware source and verification](FIRMWARE.md), the [Python example](examples/watch.py), and [license notes](LICENSE.md).

**Hardware-tested baseline:** MATRIX Creator on a Raspberry Pi 3 Model B, 32-bit Raspberry Pi OS Bookworm (armhf), kernel 6.12.62+rpt-rpi-v7. Pi 4B and other combinations are unverified for this release. See the [compatibility table](COMPATIBILITY.md). This is a hardware-only release and does not require Jarvis.

## Call for hardware testers

Have a MATRIX Creator on a Raspberry Pi 4B, 64-bit Raspberry Pi OS Bookworm, or another Pi/kernel combination? Please [open an issue](https://github.com/Levvibe/matrix-creator-pi-stack/issues/new) with your Pi model, OS architecture, kernel version (`uname -r`), what works (microphones, Everloop, sensors, NFC), and any relevant error messages. Remove private information from logs before posting.

These combinations are not yet verified. Start with a spare SD card and follow the compatibility checks; never bypass the firmware or kernel ABI guards. The goal is to make the full stack easier to install and verify without relying on the legacy MATRIX package server.
