# Licenses and source

- The combined FPGA release is derived from [MATRIX Creator FPGA](https://github.com/matrix-io/matrix-creator-fpga/tree/5f8c757abbca260e2f389df79df9c52facc11541). The matching HDL archive includes the upstream GPL version 3 text, notices and build inputs. Keep it alongside the bitstream when distributing the release. See [GPL-3.0](LICENSES/GPL-3.0.txt).
- The new Linux module has an existing GPL-2.0-or-later SPDX identifier. See [GPL-2.0](LICENSES/GPL-2.0.txt).
- The original Python integration, deployment tooling and documentation are licensed under GPL-3.0-or-later. Existing notices and license terms apply to upstream material.
- The stock initialization package, stock FPGA binaries, Linux modules, HAL, programmer and AMD/Xilinx build environment are separate dependencies. Their licenses stay with their upstream projects. The AMD/Xilinx VM, installer and license files are excluded.

The Linux compatibility patch in stock/bookworm.patch is a delta against the pinned Kai fork of the MATRIX GPL kernel modules. It retains the notices in the underlying sources. The original upstream code remains at the pinned revision and the patch supplies the commissioned changes. The stock installer, unit and local configuration are original project material. Helpers are built from separately pinned source repositories and retain their respective upstream license terms. The non-free stock firmware is an explicitly retrieved dependency. [Kernel fork and licensing](https://github.com/kai5263499/matrixio-kernel-modules/tree/50ecc2a6255e9a8490c7f3fd266acfa8d98e3a8a).
