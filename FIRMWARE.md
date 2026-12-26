# Combined firmware

The standard MATRIX bus continues to use CE0. A Wishbone peripheral inside the FPGA drives the PN512 clock, select and reset separately. The PN512 selection path does not require the original CE1 input to function. The PN512 has a private kernel device and a local UNIX socket. The rest of the system continues to use the existing MATRIX kernel modules and HAL.

The exact released image and matching source are in matrix_nfc/firmware/release. The image is 340,978 bytes. Its SHA-256 is 565035103cf62ecadbe4fb7c73144a2e15d43963a89cfd09242bfafa7e161509. Verify the other release files with candidate.sha256. The checked-in constraint, pin and timing reports describe the build that produced the release.

## Build the image

The hardware target is the Spartan-6 XC6SLX4-2TQG144 on MATRIX Creator. The tested toolchain was licensed AMD/Xilinx ISE 14.7. Run inside a supported environment with a legitimate installation of the vendor tools.

~~~bash
mkdir combined
tar -xzf matrix_nfc/firmware/release/creator-nfc-v1-source.tar.gz -C combined
bash combined/build.sh combined
~~~

The resulting file is combined/creator_core/system.bit. Review clock, timing and package pin reports before using any new build. The published timing report had zero timing errors on four constraints. A bitstream being generated does not establish that it meets the timing requirements.

To reproduce the source transformation, clone [the upstream FPGA project](https://github.com/matrix-io/matrix-creator-fpga), check out 5f8c757abbca260e2f389df79df9c52facc11541 and run prepare.py with the upstream and output directories. The simulation harness sim.sh compares the old and updated microphone and MCU datapaths and exercises the NFC peripheral. [AMD ISE downloads](https://www.amd.com/en/support/downloads/adaptive-socs-and-fpgas/legacy-ise/14_7-windows.html)

## Validation history

On the original Pi 3B installation, the combined image survived a reboot and supported concurrent eight-channel 16 kHz S16_LE capture, live IMU and environmental sensor reads, and NFC read, write, rewrite and clear on a designated NTAG215. Audio sample timing and Everloop logic were compared in simulation. The checks did not cover all expansion pins, radios, board revisions, or later kernels. The packaged standalone trial and activation differ from the commissioning scripts and have only been checked offline.
