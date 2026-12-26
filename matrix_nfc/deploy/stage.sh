#!/bin/bash
# After reviewing ISE reports and the module. Stage once. No activation.
set -euo pipefail
test "$EUID" = 0
test "$#" = 3 || { echo "stage.sh candidate.bit reviewed-sha256 matrix_nfc.ko"; exit 2; }
here=$(cd "$(dirname "$0")" && pwd)
base=/opt/matrix-nfc-v1
stock=/usr/local/sbin/matrixio-initialize
image=/usr/local/lib/matrixio/system_creator.bit
test "${#2}" = 64
test "$2" = "$(sha256sum "$1" | cut -d' ' -f1)"
test "$2" != 09bd235f9e5a17e2a4f44126d2828488627d35f121c6fa37079bc3f68d3b2d7a
test "$2" != bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce
test "$(/sbin/modinfo -F name "$3")" = matrix_nfc
test "$(/sbin/modinfo -F vermagic "$3" | cut -d' ' -f1)" = "$(uname -r)"
if ! sha256sum --check --status <<'HASHES'
99c6534df83bc842e090aed22b83aaf4f9103830a721f81da3e9dcdd8e6dc89a  /usr/local/sbin/matrixio-initialize
bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce  /usr/local/lib/matrixio/system_creator.bit
HASHES
then
    echo "Stock initializer or bitstream differs from the tested baseline. See INSTALL.md." >&2
    exit 1
fi
umask 077
mkdir "$base"
mkdir "$base/deploy" "$base/matrix_nfc"
install -m 0600 "$1" "$base/candidate.bit"
install -m 0600 "$3" "$base/matrix_nfc.ko"
install -m 0600 "$here"/../*.py "$base/matrix_nfc/"
install -m 0600 "$here"/*.{py,service,sh} "$base/deploy/"
cd "$base"
test "$2" = "$(sha256sum candidate.bit | cut -d' ' -f1)"
sha256sum "$stock" "$image" > stock.sha256
install -m 0600 "$image" stock.bit
install -m 0600 "$stock" initialize-stock
sed "s|^bitstream=.*|bitstream=$base/candidate.bit|" initialize-stock > initialize-candidate
grep -Fxq "bitstream=$base/candidate.bit" initialize-candidate
uname -r > kernel
sha256sum *.bit matrix_nfc.ko kernel initialize-* matrix_nfc/*.py deploy/* > release.sha256
echo "Staged only. No firmware, module, service or boot changes applied."
