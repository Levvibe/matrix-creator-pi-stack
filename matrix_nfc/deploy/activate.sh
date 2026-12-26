#!/bin/bash
# One-time supervised activation after a successful temporary trial.
set -euo pipefail
cd /opt/matrix-nfc-v1
test "$EUID" = 0
test ! -e enabled
test ! -e /run/matrix-nfc-ready
sha256sum --check --status stock.sha256
sha256sum --check --status release.sha256
for u in matrix-nfc-load.service matrix-nfc.service; do
    target=/etc/systemd/system/$u
    if [[ -e "$target" ]]; then cmp "deploy/$u" "$target"; else install -m 0644 "deploy/$u" "$target"; fi
done
systemctl daemon-reload
systemd-run --unit=matrix-nfc-guard --on-active=6min --timer-property=AccuracySec=1s /bin/bash "$PWD/deploy/control.sh" rollback
systemctl is-active --quiet matrix-nfc-guard.timer
recover() {
    trap - EXIT
    if /bin/bash deploy/control.sh rollback; then
        systemctl stop matrix-nfc-guard.timer
    fi
}
trap recover EXIT
touch enabled
systemctl start matrix-nfc-load
test -f /run/matrix-nfc-ready
systemctl start matrix-nfc
for i in $(seq 1 50); do
    if python3 -B -m deploy.check 2>/dev/null; then
        systemctl enable matrix-nfc-load.service matrix-nfc.service
        systemctl is-enabled matrix-nfc-load.service matrix-nfc.service
        systemctl stop matrix-nfc-guard.timer
        trap - EXIT
        echo "Activated and verified"
        exit 0
    fi
    sleep 1
done
exit 1
