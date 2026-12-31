#!/bin/sh
# Installs or updates PlugNap on Ubuntu. Run: sudo ./linux/install.sh
set -eu
cd "$(dirname "$0")"
id=io.github.mnasirayub.PlugNap

[ "$(id -u)" = 0 ] || { echo "Run this with sudo: sudo ./linux/install.sh" >&2; exit 1; }
if [ "${1:-}" != --force ] && ! python3 -B -c 'import plugnap, sys; sys.exit(not any(b.kind for b in plugnap.find_batteries()))'; then
    echo "This laptop's Linux driver has no charge limit, so PlugNap cannot help here. Nothing was installed." >&2
    exit 1
fi
if ! python3 -c 'import gi; gi.require_version("Gtk", "4.0"); gi.require_version("Adw", "1")' 2>/dev/null || ! command -v pkexec >/dev/null; then
    apt-get install -y python3-gi gir1.2-gtk-4.0 gir1.2-adw-1 pkexec || apt-get install -y python3-gi gir1.2-gtk-4.0 gir1.2-adw-1 policykit-1
fi

install -d /usr/lib/plugnap
install -m 644 plugnap.py window.py /usr/lib/plugnap/
install -m 755 uninstall.sh /usr/lib/plugnap/
install -m 755 plugnap plugnap-window /usr/bin/
install -m 644 plugnap.service plugnap.timer /etc/systemd/system/
install -D -m 644 $id.policy /usr/share/polkit-1/actions/$id.policy
install -D -m 644 $id.desktop /usr/share/applications/$id.desktop
install -D -m 644 ../src/app.png /usr/share/icons/hicolor/128x128/apps/$id.png
gtk-update-icon-cache -q /usr/share/icons/hicolor 2>/dev/null || true

systemctl daemon-reload
systemctl enable plugnap.service
systemctl enable --now plugnap.timer
systemctl start plugnap.service
echo "PlugNap is installed. Open it from your apps, or type: plugnap"
plugnap status
