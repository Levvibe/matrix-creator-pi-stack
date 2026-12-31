# Install the stock MATRIX Creator stack on a spare SD card

This installer targets **MATRIX Creator, Raspberry Pi 3 Model B Rev 1.2, Raspberry Pi OS Bookworm 32-bit (armhf), and Linux 6.12.62+rpt-rpi-v7**. The original system at that configuration was hardware-tested. The standalone installer was validated through offline builds, simulated installation and rollback; a fresh-card hardware trial has not yet been performed. Keep your original SD card available to restore the working system.

## 1. Verify the OS and kernel

Install Raspberry Pi OS Bookworm 32-bit on a spare SD card. With the Pi powered down, attach the Creator board. Boot the spare card, then run:

```sh
cat /etc/os-release
dpkg --print-architecture
uname -r
tr -d '\000' </proc/device-tree/model
```

Continue only with the model, architecture, OS and kernel above. The generic Bookworm image and current package repository can ship different kernels. Keep the image and modules for the same version together and reboot into the matching kernel before building. Use the official Raspberry Pi repository on the spare card. Use its signed package metadata to verify package provenance and version. If the version is unavailable, stop and use a matching Raspberry Pi OS archive. The scripts never change your kernel or package sources. [Raspberry Pi kernel and headers](https://www.raspberrypi.com/documentation/computers/linux_kernel.html)

Install the build and runtime dependencies. Check the matching image and header versions before selecting a kernel package. On a matching Pi image, the exact header package can be installed without upgrading the kernel:

```sh
sudo apt update
sudo apt install git curl build-essential cmake pkg-config device-tree-compiler \
  libftdi-dev libusb-dev libfftw3-dev libgflags-dev libcrypt-dev \
  alsa-utils kmod python3
sudo apt install linux-headers-6.12.62+rpt-rpi-v7
test -r /lib/modules/$(uname -r)/build/Module.symvers
command -v pinctrl
```

If your spare card boots a different Bookworm kernel and the signed repository only offers a newer one, the official package pool contains the older kernel. Search the pool for the four files below with the exact suffix/version. Use only files you can authenticate against trusted Raspberry Pi package metadata. Install the matching set together on the spare SD card using `sudo apt install ./file1.deb ./file2.deb ./file3.deb ./file4.deb` with the actual filenames, reboot, and check `uname -r` again. Raspberry Pi OS may select a newer kernel already installed. Confirm the booted version before proceeding. [Official kernel package archive](https://archive.raspberrypi.com/debian/pool/main/l/linux/)

- linux-image-6.12.62+rpt-rpi-v7_6.12.62-1+rpt1~bookworm_armhf.deb
- linux-headers-6.12.62+rpt-rpi-v7_6.12.62-1+rpt1~bookworm_armhf.deb
- linux-headers-6.12.62+rpt-common-rpi_6.12.62-1+rpt1~bookworm_all.deb
- linux-kbuild-6.12.62+rpt_6.12.62-1+rpt1~bookworm_armhf.deb

## 2. Build and install

Open a terminal at the root of this repository. Run preparation and compilation as your normal user. Preparation requires a new creator-upstream directory. If a build fails, keep its output for inspection and move the incomplete build/bookworm-stock folder aside before retrying.

```sh
bash setup.sh verify-release
bash setup.sh prepare
bash setup.sh build-base
```

The script builds the source-matched kernel modules and overlay and checks the overlay checksum, module version and SPI symbol CRCs. It also builds the GPIO programmer, WiringPi and the MCU information helper from pinned sources. The helper libraries are installed under /usr/local/lib/matrixio with a dedicated loader configuration.

The stock FPGA bitstream has separate terms and is obtained directly from its original publisher. Review the terms before choosing to download it. If you already have an authorized copy, use its local path. The installer requires SHA-256 `bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce`. [Stock firmware notice](https://github.com/matrix-io/matrix-creator-init/blob/012d331a567b74ad07937964013bdb3de23ee3c0/debian/copyright)

```sh
bash setup.sh fetch-stock "$PWD/system_creator.bit"
sudo bash setup.sh install-stock "$PWD/system_creator.bit"
sudo reboot
```

Install only on the fresh matching spare card. The installer refuses an existing MATRIX installation, backs up config.txt, appends SPI and overlay settings, and enables a systemd oneshot. On boot the initializer programs FPGA SRAM, rebinds the original core, and checks the SAM3. The script uses a recovery-compatible loader with a comment scrubbed for public use. Its executable commands match the commissioned loader. No microcontroller or flash programming is part of these steps.

## 3. Check stock hardware, then consider NFC

```sh
systemctl status matrixio-initialize --no-pager
sudo journalctl -b -u matrixio-initialize --no-pager
sudo bash setup.sh hardware-check
```

Stop other audio applications first. The installer makes the two legacy raw MATRIX device nodes root-only through udev. Run the hardware tests with sudo. Verify eight distinct microphone channels, read both sensor groups and run the linked HAL Everloop example to verify LEDs by eye. Repeat after a power cycle. [C++ examples](examples/CPP.md)

The default public initializer has a different checksum because a comment was changed. The existing NFC guards still require the exact commissioned initializer. If you already have an authorized local copy with the original checksum, pass it as the optional third argument to install-stock and follow [INSTALL.md](INSTALL.md) after the stock tests. Keep the local copy private. Public default installs should stop at stock validation. The default installer and programmer rebuild need a supervised hardware trial before expanding NFC support to those bytes.

## Roll back

If optional NFC was activated, run its rollback first. On the spare card run:

```sh
sudo bash setup.sh rollback-stock
sudo poweroff
```

The installer disables its service, restores its saved boot config, removes its files and updates module and linker caches. Reboot or swap to your original SD card with power off. If you made additional edits to config.txt, remove only the final MATRIX Creator stock block and return the rest to the saved version before retrying automatic rollback. The original backup is /var/lib/matrix-creator-stock/original-config. If the Pi fails to boot, restore that file using another Linux system or return to the original card. Installed apt build dependencies remain available.
