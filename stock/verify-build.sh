#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
cd "$1"
[[ $(sha256sum matrixio.dtbo | cut -d' ' -f1) == 84929376d71156e48f57371b2e5e25fadaf25685b7129dffe872126e079979d5 ]]
modules=(core everloop gpio env imu mic codec playback regmap uart)
for module in "${modules[@]}"; do
    test "$(modinfo -F vermagic "matrixio-$module.ko")" = "6.12.62+rpt-rpi-v7 SMP mod_unload modversions ARMv7 p2v8 "
done
test "$(find . -maxdepth 1 -name '*.ko' | wc -l)" -eq "${#modules[@]}"
actual=$(modprobe --dump-modversions matrixio-mic.ko |
    awk '$2 ~ /^matrixio_(read|write)$/ {print $1, $2}' | LC_ALL=C sort)
test "$actual" = $'0x04fcc2f3 matrixio_read\n0xa64cb2b8 matrixio_write'
echo 'Verified overlay, armv7 module ABI and MATRIX SPI symbol versions.'
