#!/bin/bash
# Run with other MATRIX audio apps stopped.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
printf 'Kernel: %s\n' "$(uname -r)"
printf 'Board: '
tr -d '\000' < /proc/device-tree/model
printf '\n'
test -c /dev/matrixio_everloop || { echo 'MATRIX Everloop device missing' >&2; exit 1; }
/sbin/modinfo -n matrixio_mic
arecord -l
python3 -B "$here/../matrix_nfc/deploy/audio.py"
for name in /sys/bus/iio/devices/iio:device*/name; do
    [[ -f "$name" ]] || continue
    case "$(cat "$name")" in
        matrixio_env|matrixio_imu)
            printf '\n%s\n' "$(cat "$name")"
            for sensor in "$(dirname "$name")"/in_*_raw; do
                [[ -f "$sensor" ]] || continue
                printf '%s %s\n' "$(basename "$sensor")" "$(cat "$sensor")"
            done
            ;;
    esac
done
