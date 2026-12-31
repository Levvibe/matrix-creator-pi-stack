#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail
repo=$(cd "$(dirname "$0")/.." && pwd -P)
state=/var/lib/matrix-creator-stock
boot=/boot/firmware/config.txt
kernel=6.12.62+rpt-rpi-v7
mods="/lib/modules/$kernel/updates/matrix-creator-stock"
lib=/usr/local/lib/matrixio
service=matrixio-initialize.service
unit="/etc/systemd/system/$service"
initializer=/usr/local/sbin/matrixio-initialize
overlay=/boot/firmware/overlays/matrixio.dtbo
modules=/etc/modules-load.d/matrixio.conf
spi=/etc/modprobe.d/matrixio-spi.conf
ldconf=/etc/ld.so.conf.d/matrix-creator-stock.conf
rules=/etc/udev/rules.d/99-matrix-creator-stock.rules

die() { echo "$*" >&2; exit 1; }
[[ $EUID == 0 && $(dpkg --print-architecture) == armhf &&
   $(tr -d '\000' </proc/device-tree/model) == 'Raspberry Pi 3 Model B Rev 1.2' ]] ||
    die 'Requires root and the exact Pi 3B / armhf baseline.'
. /etc/os-release
[[ ${VERSION_CODENAME:-} == bookworm ]] || die 'Requires Bookworm.'
test -f "$boot" && test -d /boot/firmware/overlays || die 'Bookworm boot layout missing.'
exec 9>/run/lock/matrix-creator-stock.lock
flock -x 9

write_boot_config() {
    local temporary
    temporary=$(mktemp "$boot.matrix-stock.XXXXXXXX")
    if ! cat -- "$1" > "$temporary" || ! mv -fT -- "$temporary" "$boot"; then
        rm -f -- "$temporary"
        return 1
    fi
}

rollback() {
    test -f "$state/created" && test -f "$state/original-config"
    if [[ -e /opt/matrix-nfc-v1/enabled || -e /run/matrix-nfc-ready ]]; then
        die 'Roll back optional NFC before removing stock.'
    fi
    if [[ -e "$state/installed-config" ]] && ! cmp -s "$boot" "$state/original-config" &&
       ! cmp -s "$boot" "$state/installed-config"; then
        die 'Boot config has further edits. Remove only the MATRIX Creator stock block and retry.'
    fi
    if [[ -e "$unit" ]]; then systemctl disable "$service"; fi
    if [[ -e "$state/installed-config" ]] && cmp -s "$boot" "$state/installed-config"; then
        write_boot_config "$state/original-config"
    fi
    while IFS= read -r path; do
        if [[ -d "$path" && ! -L "$path" ]]; then rmdir -- "$path" || true
        else rm -f -- "$path"; fi
    done < <(tac "$state/created")
    depmod "$kernel"
    ldconfig
    systemctl daemon-reload
    mv -- "$state" "$state.rolled-back-$(date +%s%N)"
    echo 'Stock installation removed from next boot. Shut down before disconnecting the board.'
}

case "${1:-}" in
  rollback) rollback; exit ;;
  install) [[ $(uname -r) == "$kernel" ]] || die "Boot the supported kernel first." ;;
  *) exit 2 ;;
esac
image=${2:-}
init_source=${3:-"$repo/stock/matrixio-initialize"}
build="$repo/build/bookworm-stock/install"
test -f "$image" || die 'Supply a locally obtained stock bitstream.'
[[ $(sha256sum "$image" | cut -d' ' -f1) == bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce ]] ||
    die 'Stock bitstream checksum mismatch.'
init_hash=$(sha256sum "$init_source" | cut -d' ' -f1)
case "$init_hash" in
  99c6534df83bc842e090aed22b83aaf4f9103830a721f81da3e9dcdd8e6dc89a|a62002a2aa50ac4ce931ef775a06cc46d2fcea78e272cb43c987673896c8d7dc) ;;
  *) die 'Unexpected stock initializer checksum.' ;;
esac
test -x /usr/bin/pinctrl || die 'Missing Raspberry Pi pinctrl utility.'
(cd "$build" && sha256sum -c SHA256SUMS)
bash "$repo/stock/verify-build.sh" "$build"
for path in "$state" "$mods" "$lib" "$unit" "$initializer" "$overlay" "$modules" "$spi" "$ldconf" "$rules" /opt/matrix-nfc-v1; do
    [[ ! -e "$path" && ! -L "$path" ]] || die "Existing installation or path $path. Use a fresh SD card."
done
if systemctl cat "$service" >/dev/null 2>&1 || modinfo -n matrixio-core >/dev/null 2>&1 ||
    grep -Eq '^[[:space:]]*dtoverlay[[:space:]]*=[[:space:]]*matrixio([,[:space:]#]|$)' "$boot"; then
    die 'Existing MATRIX setup detected. Use a fresh SD card.'
fi

umask 077
mkdir "$state"
cp -- "$boot" "$state/original-config"
touch "$state/created"
cp -- "$boot" "$state/installed-config"
printf '\n[all]\n# MATRIX Creator stock installer\ndtparam=spi=on\ndtoverlay=matrixio\n' >> "$state/installed-config"
trap 'rc=$?; trap - EXIT; (( rc == 0 )) || { rollback || true; exit "$rc"; }' EXIT
put() {
    printf '%s\n' "$3" >> "$state/created"
    install -m "$1" -- "$2" "$3"
}
for dir in "$mods" "$lib"; do
    printf '%s\n' "$dir" >> "$state/created"
    install -d -m 755 -- "$dir"
done
for module in "$build/"*.ko; do put 644 "$module" "$mods/${module##*/}"; done
for helper in "$build/"{xc3sprog,firmware_info,*.so,*.so.*}; do
    put 755 "$helper" "$lib/${helper##*/}"
done
put 644 "$image" "$lib/system_creator.bit"
put 755 "$init_source" "$initializer"
put 644 "$repo/stock/$service" "$unit"
put 644 "$build/matrixio.dtbo" "$overlay"
put 644 "$repo/stock/matrixio.conf" "$modules"
put 644 "$repo/stock/matrixio-spi.conf" "$spi"
printf '%s\n' "$lib" > "$state/loader.conf"
put 644 "$state/loader.conf" "$ldconf"
put 644 "$repo/stock/99-matrix-creator-stock.rules" "$rules"
ldconfig
depmod "$kernel"
systemctl daemon-reload
systemctl enable "$service"
cmp -s "$boot" "$state/original-config" || die 'Boot config changed during installation.'
write_boot_config "$state/installed-config"
trap - EXIT
echo 'Stock files installed for next boot. Reboot the spare card, then run the hardware checks.'
