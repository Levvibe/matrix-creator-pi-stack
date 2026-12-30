#!/bin/bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Safe stock preparation and diagnostics; no automatic installation.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd -P)
source_dir="$here/creator-upstream"
usage() {
  cat <<'HELP'
Usage: bash setup.sh COMMAND
  prepare          fetch pinned upstream sources (new directory only)
  preflight        read-only report of compatibility and stock prerequisites
  build-base       build stock modules/overlay; does not install or load them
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
    printf "%s\\n" "bd9fe1928454aad9e25fdc54ad28fb174ab6c8c54594162d6050c426ecfee1ce  $source_dir/matrix-creator-init/blob/system_creator.bit" | sha256sum -c -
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
    make -C "$source_dir/matrixio-kernel-modules/src"
    echo 'Build complete; no files installed. The produced modules are not hardware-validated.'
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
