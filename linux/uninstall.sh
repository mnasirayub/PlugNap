#!/bin/sh
# Removes PlugNap and puts the earlier charge settings back. Run: sudo /usr/lib/plugnap/uninstall.sh
set -eu
id=io.github.mnasirayub.PlugNap

[ "$(id -u)" = 0 ] || { echo "Run this with sudo: sudo /usr/lib/plugnap/uninstall.sh" >&2; exit 1; }
systemctl disable --now plugnap.timer plugnap.service 2>/dev/null || true
if ! plugnap restore; then
    systemctl enable plugnap.service
    systemctl enable --now plugnap.timer
    echo "The earlier charge settings could not be restored, so nothing was removed." >&2
    exit 1
fi
rm -f /etc/systemd/system/plugnap.service /etc/systemd/system/plugnap.timer /usr/bin/plugnap /usr/bin/plugnap-window \
    /usr/share/polkit-1/actions/$id.policy /usr/share/applications/$id.desktop /usr/share/icons/hicolor/128x128/apps/$id.png \
    /etc/plugnap.json /var/lib/plugnap/original.json /run/plugnap-full-once /run/plugnap-tried.json
rm -rf /usr/lib/plugnap
rmdir /var/lib/plugnap 2>/dev/null || true
systemctl daemon-reload
echo "PlugNap is removed."
