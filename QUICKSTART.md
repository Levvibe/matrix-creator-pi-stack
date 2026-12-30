# Fresh Raspberry Pi setup (preview)

This branch prepares a future standalone MATRIX Creator installer; it is **not yet a validated clean-install release**. It does not bundle Jarvis. The existing NFC installer is usable on the specifically matched stock setup described below.

## 1. Prepare a spare SD card

Use Raspberry Pi OS Bookworm **32-bit**, on a Raspberry Pi 3 Model B and a MATRIX Creator (not MATRIX Voice). The original integration used kernel **6.12.62+rpt-rpi-v7**. Do not downgrade a working machine or remove another kernel to force a match. Save your current SD card and power the Pi off before fitting the board. Boot, then use a terminal on the Pi.

Install Git and the common build dependencies using the Raspberry Pi OS package repositories. The exact booted kernel headers must be available; don't force an unrelated kernel's headers.

```bash
sudo apt update
sudo apt install git build-essential cmake device-tree-compiler python3 alsa-utils kmod libusb-dev libftdi-dev libfftw3-dev libgflags-dev
git clone https://github.com/Levvibe/matrix-creator-pi-stack.git
cd matrix-creator-pi-stack
git switch standalone-install-preview
bash setup.sh prepare
```

The last command downloads the pinned upstream MATRIX kernel modules, FPGA initializer, HAL and JTAG programmer into a new local source directory. It does not add the defunct MATRIX package feed, install a driver, program firmware, or touch the boot configuration.

## 2. Build and inspect the stock components

```bash
bash setup.sh preflight
bash setup.sh build-base
```

The build attempts the pinned stock kernel modules and device-tree overlay in the isolated checkout. This is deliberately not an installation command. Raspberry Pi OS 6.12 may need compatibility patches. The pinned references are not a guaranteed match to the original Pi.

**Current blocker to a clean install:** The original hardware-tested installation used a local `/usr/local/sbin/matrixio-initialize` script and kernel source not yet reproduced by a fresh install. The required stock FPGA bitstream has been located and verified: pinned initializer commit `012d331a567b74ad07937964013bdb3de23ee3c0`, `blob/system_creator.bit`, SHA-256 `bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce`. The unmodified upstream scripts have a different service and directory layout. The JTAG programmer depends on WiringPi, and the compiler/library combination is not yet validated for Bookworm. Until the original stock setup or an independently tested replacement is available, do not install the unverified base build or program a candidate FPGA. [Stock setup details](STOCK-SETUP.md).

## 3. Existing stock setup (exact match only)

If you already have the tested kernel and functioning stock MATRIX driver/initializer, run:

```bash
bash setup.sh verify-release
sudo bash setup.sh hardware-check
bash setup.sh preflight
```

Then follow [INSTALL.md](INSTALL.md). The original hashes and kernel module ABI checks remain mandatory. The supervised NFC trial automatically restores stock; **only activate after the trial passes**. For rollback, see the rollback section in the same document.

## 4. Hardware validation checklist

- Microphone array: the script captures one second locally and verifies eight distinct channels; no recording is retained.
- Everloop: the script checks the character device. Use the HAL example in [examples/CPP.md](examples/CPP.md) and visually confirm LEDs illuminate; the device check alone is not a visible LED test.
- IMU and environmental sensors: the script confirms each IIO group exposes readable raw data. Real sensor accuracy requires a physical test.
- NFC: run `sudo bash setup.sh hardware-check --nfc` after activation. Follow the [NFC reader example](INSTALL.md#read-and-write-a-test-tag) with a spare, owned writable test tag for a read/write/verify test.
- Reboot and repeat health tests, then roll back once and confirm stock audio/LED/sensors remain functional.

## Call for testers

Pi 4B, Pi 5 or 64-bit Bookworm owners: please open a [GitHub issue](https://github.com/Levvibe/matrix-creator-pi-stack/issues) with your Pi model, OS and kernel, driver build outcome, and hardware results. These configurations are not currently supported or verified by this release. Never post card IDs, recordings, keys, Wi-Fi credentials or personal paths. Do not bypass guards or use your only SD card.
