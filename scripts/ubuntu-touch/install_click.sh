#!/bin/sh
# Installs the newest click from build-ut/ (or the one given) on the phone over adb, as the OpenStore
# app does: through Lomiri's click service (com.lomiri.click.Install). A running wiliwili is stopped.
#
#   scripts/ubuntu-touch/install_click.sh [file.click]
set -eu
SRC=$(cd "$(dirname "$0")/../.." && pwd)
CLICK=${1:-$(ls -t "$SRC"/build-ut/wiliwili.alphaliu01_*_arm64.click 2>/dev/null | head -1)}
[ -n "$CLICK" ] && [ -f "$CLICK" ] || { echo "no click: run build_click.sh first" >&2; exit 1; }
FILE=$(basename "$CLICK")
PACKAGE=${FILE%%_*}
adb shell "export XDG_RUNTIME_DIR=/run/user/\$(id -u) DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/\$(id -u)/bus
  for u in \$(systemctl --user list-units --plain --no-legend 'lomiri-app-launch--application-click--${PACKAGE}_*' | awk '{print \$1}'); do
    systemctl --user stop \"\$u\"
  done"
adb push "$CLICK" "/home/phablet/$FILE" > /dev/null
adb shell "gdbus call --system --dest com.lomiri.click --object-path /com/lomiri/click \
  --method com.lomiri.click.Install /home/phablet/$FILE > /dev/null && sleep 8 && rm -f /home/phablet/$FILE \
  && click list | grep '^$PACKAGE'"
