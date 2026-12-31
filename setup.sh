#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Stock build, explicit installation, rollback and hardware diagnostics.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
source_dir="$here/creator-upstream"
usage() {
  cat <<'HELP'
Usage: bash setup.sh COMMAND
  prepare          fetch pinned upstream sources (new directory only)
  preflight        read-only report of compatibility and stock prerequisites
  fetch-stock PATH obtain the pinned non-free image from its original publisher
  build-base       build helpers and stock modules for the exact running kernel
  install-stock IMAGE [ORIGINAL_INITIALIZER]   install for next boot (sudo)
  rollback-stock   remove this installer's stock files for next boot (sudo)
  verify-release   verify candidate firmware and run offline NFC tests
  hardware-check [--nfc]  test installed hardware; existing apps must be stopped
See QUICKSTART.md before installing anything.
HELP
}
check() {
  local label=$1; shift
  if "$@" >/dev/null 2>&1; then
    printf 'PASS: %s\n' "$label"
  else
    printf 'MISSING/UNVERIFIED: %s\n' "$label"
    result=1
  fi
}
stock_hashes() {
  sha256sum --check --status <<'HASHES'
99c6534df83bc842e090aed22b83aaf4f9103830a721f81da3e9dcdd8e6dc89a  /usr/local/sbin/matrixio-initialize
bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce  /usr/local/lib/matrixio/system_creator.bit
HASHES
}
require_tested_host() {
  local model arch version kernel
  [[ -r /proc/device-tree/model ]] || { echo 'No Raspberry Pi model found.' >&2; return 1; }
  model=$(tr -d '\000' </proc/device-tree/model)
  arch=$(dpkg --print-architecture)
  kernel=$(uname -r)
  version=$(grep -E '^VERSION_CODENAME=' /etc/os-release | cut -d= -f2 | tr -d '"')
  [[ "$model" == 'Raspberry Pi 3 Model B Rev 1.2' && "$arch" == armhf && "$version" == bookworm && "$kernel" == 6.12.62+rpt-rpi-v7 ]]
}
case "${1:-}" in
  prepare)
    [[ $# -eq 1 ]] || { usage; exit 2; }
    [[ "$EUID" != 0 ]] || { echo 'Run as your normal user.' >&2; exit 1; }
    bash "$here/upstream/fetch.sh" "$source_dir"
    git -C "$source_dir/matrixio-kernel-modules" -c core.autocrlf=false apply "$here/stock/bookworm.patch"
    (cd "$source_dir/matrixio-kernel-modules"; sha256sum -c "$here/stock/kernel.sha256")
    git -C "$source_dir/matrix-creator-hal" -c core.autocrlf=false apply "$here/stock/hal-wiringpi.patch"
    (cd "$source_dir/matrix-creator-hal"; sha256sum -c "$here/stock/hal.sha256")
    ;;
  fetch-stock)
    [[ $# -eq 2 && "$EUID" != 0 ]] || { usage; exit 2; }
    [[ ! -e "$2" && ! -L "$2" ]] || { echo 'Destination exists.' >&2; exit 1; }
    echo 'Read the stock firmware terms linked in STOCK-SETUP.md before retrieving.'
    scratch=$(mktemp)
    trap 'rm -f -- "$scratch"' EXIT
    curl -fLSs --proto '=https' --max-time 60 -o "$scratch" https://raw.githubusercontent.com/matrix-io/matrix-creator-init/012d331a567b74ad07937964013bdb3de23ee3c0/blob/system_creator.bit
    echo "bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce  $scratch" | sha256sum -c -
    (set -o noclobber; cat "$scratch" > "$2")
    ;;
  install-stock)
    [[ $# -eq 2 || $# -eq 3 ]] || { usage; exit 2; }
    require_tested_host || { echo 'Exact Bookworm baseline required.' >&2; exit 1; }
    shift
    bash "$here/stock/install.sh" install "$@"
    ;;
  rollback-stock)
    [[ $# -eq 1 ]] || { usage; exit 2; }
    bash "$here/stock/install.sh" rollback
    ;;
  preflight)
    [[ $# -eq 1 ]] || { usage; exit 2; }
    result=0
    printf 'Kernel: %s\n' "$(uname -r)"
    printf 'Architecture: %s\n' "$(dpkg --print-architecture 2>/dev/null || echo unknown)"
    if [[ -r /proc/device-tree/model ]]; then tr -d '\000' </proc/device-tree/model; printf '\n'; fi
    check 'hardware-tested Pi/OS/kernel configuration' require_tested_host
    check 'running-kernel headers' test -d "/lib/modules/$(uname -r)/build"
    check 'stock initializer service installed' systemctl cat matrixio-initialize.service
    check 'installed MATRIX microphone module' /sbin/modinfo -n matrixio_mic
    check 'Everloop device present' test -c /dev/matrixio_everloop
    check 'exact stock initializer and firmware hashes' stock_hashes
    if [[ $result != 0 ]]; then
      echo 'Not ready for NFC staging; see QUICKSTART.md and INSTALL.md. Do not bypass checks.'
    fi
    exit "$result"
    ;;
  build-base)
    [[ $# -eq 1 ]] || { usage; exit 2; }
    [[ "$EUID" != 0 ]] || { echo 'Run as your normal user.' >&2; exit 1; }
    require_tested_host || { echo 'This preview only attempts builds for the hardware-tested configuration.' >&2; exit 1; }
    test -d "/lib/modules/$(uname -r)/build" || { echo 'Matching kernel headers required.' >&2; exit 1; }
    test -d "$source_dir/matrixio-kernel-modules/src" || { echo 'Run prepare first.' >&2; exit 1; }
    bash "$here/stock/build.sh" full
    ;;
  verify-release)
    [[ $# -eq 1 ]] || { usage; exit 2; }
    (cd "$here/matrix_nfc/firmware/release" && sha256sum -c candidate.sha256)
    (cd "$here" && python3 -B -m unittest discover -s matrix_nfc/tests -v)
    ;;
  hardware-check)
    shift
    bash "$here/examples/hardware-check.sh" "$@"
    ;;
  --help|-h|'') usage ;;
  *) usage >&2; exit 2 ;;
esac
