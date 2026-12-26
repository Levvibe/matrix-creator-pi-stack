#!/bin/bash
# Build in a fresh scratch directory. No install, insmod or changes to core.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
src=${1:-$HOME/matrixio-kernel-modules/src}
out=$(mktemp -d "$PWD/nfc-build.XXXXXXXX")
cp "$src"/matrixio-core.{c,h} "$here"/matrix_nfc.c "$out/"
printf '%s\n' 'obj-m += matrixio-core.o matrix_nfc.o' > "$out/Kbuild"
nice -n 15 make -s -C "/lib/modules/$(uname -r)/build" M="$out" modules
# Compare imported symbols to those used by the installed microphone driver.
for path in "$out/matrix_nfc.ko" "$(/sbin/modinfo -n matrixio_mic)"; do
    /sbin/modprobe --dump-modversions "$path" | awk '$2 ~ /^matrixio_(read|write)$/ {print $1, $2}' | sort > "$out/$(basename "$path").versions"
done
test "$(wc -l < "$out/matrix_nfc.ko.versions")" = 2
cmp "$out/matrix_nfc.ko.versions" "$out/$(basename "$(/sbin/modinfo -n matrixio_mic)").versions"
cat "$out/matrix_nfc.ko.versions"
echo "Verified module $out/matrix_nfc.ko"
