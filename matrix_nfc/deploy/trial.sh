#!/bin/bash
# Supervised, one-time trial. The stock path stays enabled. The independent
# rollback timer survives disconnection and runs even if this process fails.
set -euo pipefail
cd /opt/matrix-nfc-v1
test "$EUID" = 0
test ! -e enabled
test ! -e /run/matrix-nfc-ready
sha256sum -c --status stock.sha256
sha256sum -c --status release.sha256
rm -f trial-passed.sha256
for u in matrix-nfc-load.service matrix-nfc.service; do
    test ! -e "/etc/systemd/system/$u"
    test ! -e "/run/systemd/system/$u"
    install -m 0644 "deploy/$u" "/run/systemd/system/$u"
done
systemctl daemon-reload
systemd-run --unit=matrix-nfc-rescue --on-active=5min --timer-property=AccuracySec=1s /bin/bash "$PWD/deploy/control.sh" rollback
systemctl is-active --quiet matrix-nfc-rescue.timer
recover() {
    result=$?
    trap - EXIT
    if /bin/bash deploy/control.sh rollback; then
        systemctl stop matrix-nfc-rescue.timer
        for u in matrix-nfc-load.service matrix-nfc.service; do
            cmp "deploy/$u" "/run/systemd/system/$u"
            rm -- "/run/systemd/system/$u"
        done
        systemctl daemon-reload
        if (( result == 0 )); then
            sha256sum release.sha256 > trial-passed.sha256
            echo "Trial passed and stock firmware restored."
        fi
        exit "$result"
    else
        echo "Automatic recovery still scheduled" >&2
        exit 2
    fi
}
trap recover EXIT
python3 -B deploy/audio.py
/bin/bash deploy/control.sh load
systemctl start matrix-nfc
for i in $(seq 1 40); do
    if python3 -B -m deploy.check 2>/dev/null; then
        sleep 3
        python3 -B -m deploy.check
        exit 0
    fi
    sleep 1
done
journalctl --no-pager -n 14 -u matrix-nfc
exit 1
