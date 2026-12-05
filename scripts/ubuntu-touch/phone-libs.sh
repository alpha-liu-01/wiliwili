#!/bin/sh
# Lists the shared libraries an Ubuntu Touch phone already has (file names, one per line), into
# phone-libs.txt next to this script. build.sh bundles only the libraries that are not in that list.
# Reads from the phone only. Needs exactly one phone on adb.
#
#   scripts/ubuntu-touch/phone-libs.sh
#
# The list is committed, so the build needs no phone. Refresh it when the phone moves to a new Ubuntu
# Touch release, from a phone with a stock system (packages added by hand would hide libraries that
# other phones lack).
set -eu
OUT=$(cd "$(dirname "$0")" && pwd)/phone-libs.txt
adb shell 'for d in /usr/lib/aarch64-linux-gnu /lib/aarch64-linux-gnu /usr/lib /lib; do
    ls "$d" 2>/dev/null | grep -E "\.so(\.[0-9]+)*$"; done | sort -u' | tr -d '\r' > "$OUT.new"
[ -s "$OUT.new" ] || { rm -f "$OUT.new"; echo "no libraries read: is one phone on adb?" >&2; exit 1; }
mv "$OUT.new" "$OUT"
echo "$OUT: $(wc -l < "$OUT") libraries"
