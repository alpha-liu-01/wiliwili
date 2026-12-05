#!/bin/sh
# Copies a build to the phone over adb, for testing before there is a click.
#
#   scripts/ubuntu-touch/push.sh [release|debug] [sdl2|glfw]
#       -> /home/phablet/wiliwili-ut/wiliwili-<backend>-<type>/  (start it with its run.sh)
#
# Replaces that folder on the phone. wiliwili's settings are kept: they live in ~/.config/wiliwili/.
set -eu
SRC=$(cd "$(dirname "$0")/../.." && pwd)
NAME=wiliwili-${2:-sdl2}-${1:-release}
DEST=/home/phablet/wiliwili-ut
[ -x "$SRC/build-ut/$NAME/bin/wiliwili" ] || { echo "not built: build-ut/$NAME" >&2; exit 1; }
adb shell "mkdir -p $DEST && rm -rf $DEST/$NAME"
adb push "$SRC/build-ut/$NAME" "$DEST/" > /dev/null
echo "pushed: $DEST/$NAME"
