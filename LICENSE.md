# Licenses and source

- The combined FPGA release is derived from [MATRIX Creator FPGA](https://github.com/matrix-io/matrix-creator-fpga/tree/5f8c757abbca260e2f389df79df9c52facc11541). The matching HDL archive includes the upstream GPL version 3 text, notices and build inputs. Keep it alongside the bitstream when distributing the release. See [GPL-3.0](LICENSES/GPL-3.0.txt).
- The new Linux module has an existing GPL-2.0-or-later SPDX identifier. See [GPL-2.0](LICENSES/GPL-2.0.txt).
- The original Python integration, local deployment tooling and documentation in this package are prepared for release under GPL-3.0-or-later. The publisher should confirm this license grant before making the repo public. Existing notices and terms take precedence for upstream material.
- The stock initialization package, stock FPGA binaries, Linux modules, HAL, programmer and AMD/Xilinx build environment are separate dependencies. Their licenses stay with their upstream projects. The AMD/Xilinx VM, installer and license files are excluded.
