#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
sources="$repo/creator-upstream"
kernel=6.12.62+rpt-rpi-v7
headers="/lib/modules/$kernel/build"
out="$repo/build/bookworm-stock"
case "${1:-}" in
  userspace) ;;
  full) test -r "$headers/Module.symvers" ;;
  *) exit 2 ;;
esac
test "$(id -u)" != 0
for tool in make cmake gcc g++ readelf git; do command -v "$tool" >/dev/null; done
(cd "$sources/matrixio-kernel-modules"; sha256sum -c "$repo/stock/kernel.sha256")
(cd "$sources/matrix-creator-hal"; sha256sum -c "$repo/stock/hal.sha256")
mkdir -p "$repo/build"
mkdir "$out"
trap 'echo "Build stopped. Move the incomplete build/bookworm-stock aside before retrying." >&2' ERR
wpi="$sources/WiringPi"
prefix="$out/deps"
make -C "$wpi/wiringPi" -j2
make -C "$wpi/wiringPi" install DESTDIR="$prefix" PREFIX="" LDCONFIG=true
export CPATH="$prefix/include"
export LIBRARY_PATH="$prefix/lib"
export LD_LIBRARY_PATH="$prefix/lib"
make -C "$wpi/devLib" -j2
make -C "$wpi/devLib" install DESTDIR="$prefix" PREFIX="" LDCONFIG=true
cmake -S "$sources/xc3sprog" -B "$out/xc3sprog" -DCMAKE_BUILD_TYPE=Release \
    -DUSE_FTD2XX=OFF -DUSE_WIRINGPI=ON "-DCMAKE_LIBRARY_PATH=$prefix/lib"
cmake --build "$out/xc3sprog" --target xc3sprog -j2
cmake -S "$sources/matrix-creator-hal" -B "$out/hal" "-DCMAKE_LIBRARY_PATH=$prefix/lib"
cmake --build "$out/hal" --target firmware_info -j2
mkdir "$out/install"
install -m 755 "$out/xc3sprog/xc3sprog" "$out/hal/demos/firmware_info" "$out/install/"
install -m 755 "$prefix/lib/libwiringPi.so" "$out/install/libwiringPi.so"
install -m 755 "$prefix/lib/libwiringPiDev.so" "$out/install/libwiringPiDev.so"
for lib in "$prefix"/lib/libwiringPi*.so.*; do install -m 755 "$lib" "$out/install/"; done
install -m 755 "$out/hal/demos/driver/libmatrix_creator_hal.so" "$out/install/"
for bin in xc3sprog firmware_info; do
    readelf -h "$out/install/$bin" | grep -Eq 'Machine:[[:space:]]+ARM$'
    if LD_LIBRARY_PATH="$out/install" ldd "$out/install/$bin" | grep -q 'not found'; then
        echo "Unresolved runtime dependency in $bin" >&2
        exit 1
    fi
done
if [[ $1 == full ]]; then
    make -C "$sources/matrixio-kernel-modules/src" -j2 KDIR="$headers"
    install -m 644 "$sources/matrixio-kernel-modules/src/"*.ko "$out/install/"
    install -m 644 "$sources/matrixio-kernel-modules/src/matrixio.dtbo" "$out/install/"
    bash "$repo/stock/verify-build.sh" "$out/install"
    (cd "$out/install"; sha256sum -- * > SHA256SUMS)
fi
echo "Build complete. No drivers or services installed."
