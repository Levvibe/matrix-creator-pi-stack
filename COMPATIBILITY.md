# Raspberry Pi and operating system compatibility

The combined MATRIX Creator NFC firmware and driver were tested together on this setup:

| Component | Hardware-tested configuration |
| --- | --- |
| Add-on board | MATRIX Creator with onboard PN512 |
| Raspberry Pi | Raspberry Pi 3 Model B, revision 1.2 |
| Operating system | 32-bit Raspberry Pi OS Bookworm (Debian 12, armhf) |
| Kernel | 6.12.62+rpt-rpi-v7 |
| MATRIX base | Working stock MATRIX initializer, core and audio drivers described in [INSTALL.md](INSTALL.md) |

The original installation passed NFC and eight-channel audio checks. The standalone GitHub deployment scripts have passed offline checks and still need a fresh hardware trial.

| Other configuration | Release status |
| --- | --- |
| Pi 4 Model B and other Pi 3 variants | Untested with this NFC release |
| Pi 5, Pi Zero series and other Pi models | Untested with this NFC release |
| 64-bit Raspberry Pi OS, Trixie, earlier releases and other kernels | Untested with this NFC release |
| Ubuntu, Home Assistant OS, Windows and other host systems | No supported installation in this release |
| MATRIX Voice | Outside the scope of this Creator-specific release |

The FPGA image runs on the Creator board. The Raspberry Pi still needs a compatible device-tree overlay, kernel drivers and stock initialization path. A matching GPIO header or a working upstream MATRIX installation alone does not establish compatibility with this release. Use the checks in [INSTALL.md](INSTALL.md) before staging. Each new combination needs a hardware check of stock startup, NFC, audio and rollback before it can be listed as tested.
