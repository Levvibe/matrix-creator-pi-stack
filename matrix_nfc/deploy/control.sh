#!/bin/bash
# Board-specific. Only run out of the reviewed root-owned installation.
set -euo pipefail
cd /opt/matrix-nfc-v1
test "$EUID" = 0
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
stock=/usr/local/sbin/matrixio-initialize
marker=/run/matrix-nfc-ready
check_stock() {
    sha256sum --check --status stock.sha256
}
clear_flag() {
    if [[ -e enabled ]]; then mv -T enabled "disabled-$(date +%s%N)"; fi
}
restore_image() {
    check_stock || return 1
    if [[ -f "$marker" ]]; then unlink "$marker" || return 1; fi
    if [[ -d /sys/module/matrix_nfc ]]; then rmmod matrix_nfc || return 1; fi
    timeout 90 "$stock"
}
failed_load() {
    trap - EXIT INT TERM
    clear_flag
    echo "Candidate failed. Restoring stock." >&2
    restore_image || { echo "Stock initialization failed. Reboot with candidate disabled." >&2; exit 2; }
    exit 1
}
load_candidate() {
    check_stock
    sha256sum --check --status release.sha256
    test "$(uname -r)" = "$(cat kernel)"
    ! systemctl is-active --quiet matrix-nfc.service || return 1
    test ! -d /sys/module/matrix_nfc
    test ! -e "$marker"
    trap failed_load EXIT
    trap 'exit 1' TERM INT
    timeout 90 /bin/sh ./initialize-candidate
    test -c /dev/matrixio_everloop
    insmod ./matrix_nfc.ko
    udevadm settle --timeout=5
    python3 -B -c 'from matrix_nfc.scanner import Scanner
import time
with Scanner() as reader:
    time.sleep(1.1)
    status = reader.status()
    if not status["ready"] or status["fault"]:
        raise SystemExit("PN512 health check failed")'
    python3 -B deploy/audio.py
    touch "$marker"
    trap - EXIT TERM INT
}
rollback() {
    check_stock
    clear_flag
    systemctl stop matrix-nfc.service
    systemctl stop matrix-nfc-load.service
    restore_image
}
case "${1:-}" in
    load) load_candidate ;;
    rollback) rollback ;;
    check) python3 -B -m deploy.check ;;
    *) echo "Expected load, rollback or check" >&2; exit 2 ;;
esac
