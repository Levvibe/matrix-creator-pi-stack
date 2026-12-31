#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Run with other MATRIX audio and peripheral apps stopped.
set -euo pipefail
nfc=0
case "${1:-}" in
    '') ;;
    --nfc) nfc=1 ;;
    *) echo 'Usage: bash examples/hardware-check.sh [--nfc]' >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || { echo 'Unexpected arguments' >&2; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
printf 'Kernel: %s\n' "$(uname -r)"
printf 'Board: '
tr -d '\000' < /proc/device-tree/model
printf '\n'
if [[ -x /usr/local/lib/matrixio/firmware_info ]]; then
    firmware=$(timeout 10 /usr/local/lib/matrixio/firmware_info)
    printf '%s\n' "$firmware"
    grep -qx 'MCU ID = 0x10' <<< "$firmware"
    grep -qx 'MCU version = 0x180720' <<< "$firmware"
fi
if [[ -r /sys/module/spi_bcm2835/parameters/polling_limit_us ]]; then
    printf 'SPI polling limit (us): '
    cat /sys/module/spi_bcm2835/parameters/polling_limit_us
fi
test -c /dev/matrixio_everloop || { echo 'MATRIX Everloop device missing' >&2; exit 1; }
echo 'PASS: Everloop device (visual LED test still required)'
/sbin/modinfo -n matrixio_mic
arecord -l
python3 -B "$here/../matrix_nfc/deploy/audio.py"
echo 'PASS: Eight-channel audio'
imu=0
env=0
for name in /sys/bus/iio/devices/iio:device*/name; do
    [[ -f "$name" ]] || continue
    kind=$(cat "$name")
    case "$kind" in
        matrixio_env|matrixio_imu)
            printf '\n%s\n' "$kind"
            count=0
            for sensor in "$(dirname "$name")"/in_*_raw; do
                [[ -f "$sensor" ]] || continue
                if value=$(cat "$sensor"); then
                    printf '%s %s\n' "$(basename "$sensor")" "$value"
                    count=$((count+1))
                fi
            done
            if [[ $count -gt 0 ]]; then
                if [[ "$kind" == matrixio_imu ]]; then imu=1; else env=1; fi
            fi
            ;;
    esac
done
test "$imu" = 1 || { echo 'No readable IMU data' >&2; exit 1; }
test "$env" = 1 || { echo 'No readable environmental sensor data' >&2; exit 1; }
echo 'PASS: IMU and environmental sensor reads (not calibration)'
if [[ $nfc = 1 ]]; then
    [[ "$EUID" = 0 ]] || { echo 'Run the NFC check with sudo (root-only scanner socket).' >&2; exit 1; }
    bash /opt/matrix-nfc-v1/deploy/control.sh check
    echo 'PASS: NFC scanner health; use a spare owned tag for physical read/write verification'
else
    echo 'NFC not tested. Run with --nfc after activation.'
fi
