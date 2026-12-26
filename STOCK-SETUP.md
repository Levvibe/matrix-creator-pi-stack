# Prepare the stock MATRIX Creator stack

The board needs the MATRIX kernel core and peripheral modules, a boot-time FPGA and MCU initializer, the programmer it calls, and a compatible device-tree overlay. The optional C++ HAL exposes LED, sensor and audio utilities. The PN512 kernel module and combined FPGA in this repository extend that working base.

| Component | Source |
| --- | --- |
| Kernel core, microphone, IIO sensors, Everloop and overlay | [MATRIX Linux modules](https://github.com/matrix-io/matrixio-kernel-modules) |
| Stock board initialization and hardware startup | [MATRIX Creator initializer](https://github.com/matrix-io/matrix-creator-init) |
| JTAG programmer | [MATRIX xc3sprog](https://github.com/matrix-io/xc3sprog) |
| Userspace drivers and samples | [MATRIX Creator HAL](https://github.com/matrix-io/matrix-creator-hal) |
| Combined FPGA, Linux NFC driver and Python API | [NFC install](INSTALL.md) |

Use a spare SD card when changing the OS or kernel. Power off before attaching the board. Start with the upstream [Creator device setup](https://matrix-io.github.io/matrix-documentation/matrix-creator/device-setup/) and the stock driver instructions appropriate to your Raspberry Pi OS. The original documentation describes a legacy package layout. Verify that any package feed still serves your distribution before using it.

Fetch the pinned reference sources into a new directory:

~~~bash
bash upstream/fetch.sh "$PWD/creator-upstream"
~~~

These upstream reference commits were checked for availability. They are not a verified match to the commissioned Pi. Obtain the stock package, firmware and tool dependencies under their original terms.

For a source build, follow the kernel repository's README. Build with its src/Makefile and headers for the running kernel, then install the module and its device-tree overlay. Ensure your Pi's boot configuration enables the matrixio overlay. Build and install the HAL separately for C++ apps. Verify that the stock initializer programs the **Creator** FPGA correctly. [Kernel instructions](https://github.com/matrix-io/matrixio-kernel-modules) · [HAL instructions](https://github.com/matrix-io/matrix-creator-hal)

## Verify the stack

With no other app holding the MATRIX audio device, run:

~~~bash
sudo bash examples/hardware-check.sh
~~~

It checks the Everloop device node, captures eight distinct channels at 16 kHz and prints available raw IMU and environmental readings. Use the HAL Everloop example for a visual LED test and the stock service journal for initializer failures. The C++ direction-of-arrival stream and LED renderer used in development are in [examples](examples/CPP.md).

## NFC compatibility checkpoint

The earlier installation used a local /usr/local/sbin/matrixio-initialize script and a stock image at /usr/local/lib/matrixio/system_creator.bit. The upstream reference initializer uses the matrixio-devices-firmware.service layout. The NFC installer fingerprints the known-good stock pair for repeatable rollback. A clean install using only the upstream references has not been verified to recreate those exact bytes.

Run the checks in [INSTALL.md](INSTALL.md) before staging. A different stock initializer needs a port and supervised test covering stock and candidate load, audio, scanner startup and restoration. Until then the package is a preview for the matching stock layout.
