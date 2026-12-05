#!/bin/sh
# Builds the Ubuntu Touch click of wiliwili (arm64): the release build (build.sh), the click's files
# (click/: manifest, AppArmor, .desktop), the icon and the licences, packaged with UBports' click tool.
#
#   scripts/ubuntu-touch/build_click.sh   -> build-ut/wiliwili.alphaliu01_<version>_arm64.click
#
# The click is unconfined (click/wiliwili.apparmor): confined apps cannot use a controller (the
# AppArmor template denies /dev/input), and the hardware decoder needs /dev/video32 read-write and
# /dev/dma_heap/system. The version is wiliwili's last tag plus the commits since (1.6.0.N).
# CLICK_MAINTAINER overrides the maintainer line of the manifest.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../.." && pwd)
IMAGE=wiliwili-ut-cross
MAINTAINER=${CLICK_MAINTAINER:-"alpha-liu-01 <116528196+alpha-liu-01@users.noreply.github.com>"}

"$HERE/build.sh" release sdl2
BUILD=$SRC/build-ut/wiliwili-sdl2-release
ROOT=$SRC/build-ut/click-root
rm -rf "$ROOT"; mkdir -p "$ROOT/licenses"

# The version: v1.6.0-12-gabcdef0 -> 1.6.0.12; uncommitted changes noted in the description only.
DESCRIBE=$(git -C "$SRC" describe --tags --long --match 'v[0-9]*' 2>/dev/null || echo v0.0.0-0-g0000000)
VERSION=$(echo "$DESCRIBE" | sed -E 's/^v([0-9.]+)-([0-9]+)-g[0-9a-f]+$/\1.\2/')
COMMIT=$(git -C "$SRC" rev-parse --short HEAD)
DIRTY=$(git -C "$SRC" status --porcelain --untracked-files=no | grep -q . && echo ", with uncommitted changes" || true)
DESCRIPTION="Third-party Bilibili client (wiliwili by xfangfang), built for Ubuntu Touch: hardware video \
decoding (H.264, H.265, AV1), touch and controller. Source: https://github.com/alpha-liu-01/wiliwili at \
commit $COMMIT$DIRTY. Like upstream, it reports anonymous usage statistics (Google Analytics)."

# The program and its folders, as the release build has them.
cp -a "$BUILD/bin" "$BUILD/lib" "$BUILD/resources" "$BUILD/run.sh" "$ROOT/"
cp "$SRC/resources/icon/icon.png" "$ROOT/wiliwili.png"
cp "$HERE/click/wiliwili.apparmor" "$HERE/click/wiliwili.desktop" "$ROOT/"
python3 - "$HERE/click/manifest.json.in" "$ROOT/manifest.json" "$VERSION" "$DESCRIPTION" "$MAINTAINER" <<'EOF'
import json, sys
src, dst, version, description, maintainer = sys.argv[1:]
text = open(src).read()
for key, value in (("VERSION", version), ("DESCRIPTION", description), ("MAINTAINER", maintainer)):
    text = text.replace(f"@{key}@", json.dumps(value)[1:-1])
json.loads(text)
open(dst, "w").write(text)
EOF

# Licences: wiliwili's, then each bundled or built-in component's, with a summary.
cp "$SRC/LICENSE" "$ROOT/LICENSE"
lic() {   # lic <name> <file>...
    mkdir -p "$ROOT/licenses/$1"
    shift_name=$1; shift
    for f in "$@"; do [ -f "$f" ] && cp "$f" "$ROOT/licenses/$shift_name/"; done
}
M=$SRC/build-ut/src
lic ffmpeg "$M/ffmpeg/LICENSE.md" "$M/ffmpeg/COPYING.LGPLv3" "$M/ffmpeg/COPYING.LGPLv2.1"
lic mpv "$M/mpv/Copyright" "$M/mpv/LICENSE.GPL" "$M/mpv/LICENSE.LGPL"
lic libplacebo "$M/libplacebo/LICENSE"
L=$SRC/library
for d in borealis cpr lunasvg mongoose OpenCC pystring libpdr QR-Code-generator; do
    lic "$d" $(ls "$L/$d"/LICENSE* "$L/$d"/COPYING* 2>/dev/null || true)
done
for d in fmt nanovg tinyxml2 tweeny yoga glad libretro-common; do
    lic "borealis-$d" $(ls "$L/borealis/library/lib/extern/$d"/LICENSE* "$L/borealis/library/lib/extern/$d"/COPYING* 2>/dev/null || true)
done
find "$ROOT/licenses" -type d -empty -delete
cat > "$ROOT/licenses/README.md" <<EOF
# What this click contains

wiliwili (GPL-3.0, LICENSE): https://github.com/xfangfang/wiliwili; this build:
https://github.com/alpha-liu-01/wiliwili at commit $COMMIT$DIRTY. The Ubuntu Touch build scripts and
the patches below are in that repository, under scripts/ubuntu-touch/.

Bundled libraries (lib/):
- FFmpeg $(sed -n 's/^FFMPEG_VERSION=//p' "$HERE/build_media.sh"), built as LGPL-3.0 (--enable-version3):
  https://ffmpeg.org/releases/, with the patches in scripts/ubuntu-touch/patches/ffmpeg/.
- mpv $(sed -n 's/^MPV_TAG=//p' "$HERE/build_media.sh") (libmpv, GPL build): https://github.com/mpv-player/mpv,
  with the patches in scripts/ubuntu-touch/patches/mpv/.
- libplacebo $(sed -n 's/^LIBPLACEBO_TAG=//p' "$HERE/build_media.sh") (LGPL-2.1+): https://code.videolan.org/videolan/libplacebo.

Built into the program (bin/wiliwili): borealis (Apache-2.0; this build's changes on the ubuntu-touch
branch of https://github.com/alpha-liu-01/borealis) and the libraries it carries (fmt, nanovg, tinyxml2, tweeny,
yoga, ...), cpr, lunasvg, mongoose, OpenCC, pystring, libpdr, QR-Code-generator: their licences are in
the folders next to this file, their sources in wiliwili's repository (library/).

From the phone (not in this click): SDL2, libass, dav1d, PulseAudio, OpenSSL, curl, libwebp, libdrm,
D-Bus, and libhybris with the Android graphics drivers.
EOF

docker build -q -t "$IMAGE" "$HERE" > /dev/null
docker run --rm -u "$(id -u):$(id -g)" -v "$SRC/build-ut":/b "$IMAGE" \
    sh -c 'cd /b && click build --no-validate click-root > /b/click-build.log 2>&1 || { cat /b/click-build.log; exit 1; }; tail -1 /b/click-build.log'
ls -la "$SRC/build-ut/wiliwili.alphaliu01_${VERSION}_arm64.click"
