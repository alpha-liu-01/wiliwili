#!/bin/sh
# Copies a build to the phone over adb, for testing before there is a click, and adds it to Lomiri's
# app grid (a .desktop file in ~/.local/share/applications; Lomiri shows it because of X-Lomiri-Touch).
#
#   scripts/ubuntu-touch/push.sh [release|debug] [sdl2|glfw]
#       -> /home/phablet/wiliwili-ut/wiliwili-<backend>-<type>/   (start it from the app grid, or run.sh)
#       -> app "wiliwili (<backend> <type>)", app id wiliwili-ut-<backend>-<type>
#
# Started from the app grid, its log (debug level, with mpv's own verbose log: -d -t) is in the
# user's journal:
#   journalctl --user -t wiliwili-ut-<backend>-<type>
#
# Replaces that folder on the phone. wiliwili's settings are kept: they live in ~/.config/wiliwili/.
set -eu
SRC=$(cd "$(dirname "$0")/../.." && pwd)
TYPE=${1:-release}
BACKEND=${2:-sdl2}
NAME=wiliwili-$BACKEND-$TYPE
DEST=/home/phablet/wiliwili-ut
DIR=$DEST/$NAME
APP_ID=wiliwili-ut-$BACKEND-$TYPE
[ -x "$SRC/build-ut/$NAME/bin/wiliwili" ] || { echo "not built: build-ut/$NAME" >&2; exit 1; }
# systemd-cat: the program's output goes to the journal under the app id, whoever starts it.
adb shell "mkdir -p /home/phablet/.local/share/applications && cat > /home/phablet/.local/share/applications/$APP_ID.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=wiliwili ($BACKEND $TYPE)
Comment=Test build from scripts/ubuntu-touch
Exec=systemd-cat -t $APP_ID $DIR/run.sh -d -t
Path=$DIR
Icon=$DIR/resources/icon/icon.png
Terminal=false
X-Lomiri-Touch=true
X-Lomiri-Supported-Orientations=landscape
EOF
# The launcher goes first: the phone sometimes drops off USB right after a large push.
adb shell "mkdir -p $DEST && rm -rf $DIR"
adb push "$SRC/build-ut/$NAME" "$DEST/" > /dev/null
echo "pushed: $DIR (app id $APP_ID)"
