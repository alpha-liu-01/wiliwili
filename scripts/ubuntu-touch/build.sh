#!/bin/sh
# Cross-builds wiliwili for Ubuntu Touch 24.04 (arm64) from this working tree, in Docker.
#
#   scripts/ubuntu-touch/build.sh [release|debug] [sdl2|glfw]
#       -> build-ut/wiliwili-<backend>-<type>/   (bin/, lib/, resources/, run.sh)
#
# type: release (optimised, stripped) or debug (optimised with debug info, not stripped: for gdb).
# backend: the window backend. sdl2 (the default and the one the click uses) links the phone's own SDL2;
# glfw (borealis' modified GLFW, Wayland and X11, built in) is kept only to compare with while the
# libhybris route is worked out. Both draw with OpenGL ES 3, what the phone's own driver offers through
# libhybris.
#
# mpv, FFmpeg and libplacebo are our own builds (build_media.sh, run first; it rebuilds only when
# something changed): FFmpeg with V4L2 decoding for the phone's hardware decoder.
#
# The other options follow wiliwili's flatpak recipe (.flatpak-manifest.yml): the desktop platform, the
# system's curl. lib/ gets our media libraries, and of the rest only what the phone does not have
# (phone-libs.txt, from phone-libs.sh), found by following the program's library needs; the program
# finds them through its RUNPATH ($ORIGIN/../lib). Nothing that talks to the GPU is bundled. wiliwili
# reads resources/ from the current folder, so run.sh starts it from its own folder.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../.." && pwd)
TYPE=${1:-release}
BACKEND=${2:-sdl2}
# Release builds get NDEBUG: borealis' desktop toolchain sets its own release flags (-O3 -Wall) and
# takes CXXFLAGS from the environment, so CMake's -DNDEBUG is lost otherwise; wiliwili then behaves as a
# debug build (for one, not fullscreen by default).
case "$TYPE" in release) BUILD_TYPE=Release; CXXFLAGS=-DNDEBUG ;; debug) BUILD_TYPE=RelWithDebInfo; CXXFLAGS= ;;
    *) echo "type: release or debug" >&2; exit 2 ;; esac
case "$BACKEND" in
    sdl2) BACKEND_OPTS="-DUSE_SDL2=ON -DUSE_SYSTEM_SDL2=ON" ;;
    glfw) BACKEND_OPTS="-DUSE_EGL=ON -DGLFW_BUILD_WAYLAND=ON -DGLFW_BUILD_X11=ON" ;;
    *) echo "backend: sdl2 or glfw" >&2; exit 2 ;; esac
NAME=wiliwili-$BACKEND-$TYPE
OBJ=$SRC/build-ut/obj/$NAME
OUT=$SRC/build-ut/$NAME
IMAGE=wiliwili-ut-cross

if git -C "$SRC" submodule status --recursive | grep -q '^-'; then
    echo "submodules missing: git submodule update --init --recursive" >&2; exit 1
fi
# borealis changes not upstream yet (patches/borealis/): applied to the submodule's working tree if not
# there already.
for p in "$HERE"/patches/borealis/*.patch; do
    [ -e "$p" ] || continue
    if ! git -C "$SRC/library/borealis" apply --reverse --check "$p" 2> /dev/null; then
        git -C "$SRC/library/borealis" apply "$p" || { echo "cannot apply $(basename "$p")" >&2; exit 1; }
        echo "applied to borealis: $(basename "$p")"
    fi
done
"$HERE/build_media.sh"
docker build -q -t "$IMAGE" "$HERE" > /dev/null
mkdir -p "$OBJ"
rm -rf "$OUT"; mkdir -p "$OUT/bin" "$OUT/lib"

docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -e BUILD_TYPE="$BUILD_TYPE" -e TYPE="$TYPE" -e CXXFLAGS="$CXXFLAGS" \
    -v "$SRC":/src:ro -v "$OBJ":/obj -v "$OUT":/out -v "$SRC/build-ut/media":/ut-media:ro "$IMAGE" sh -euc '
    git config --global --add safe.directory "*"
    cmake -S /src -B /obj -G Ninja -DCMAKE_TOOLCHAIN_FILE=/src/scripts/ubuntu-touch/cross-aarch64.cmake \
        -DCMAKE_BUILD_TYPE=$BUILD_TYPE -DPLATFORM_DESKTOP=ON -DUSE_GLES3=ON '"$BACKEND_OPTS"' \
        -DUSE_SYSTEM_CURL=ON -DBRLS_UNITY_BUILD=ON -DCMAKE_UNITY_BUILD_BATCH_SIZE=16 \
        -DMPV_INCLUDE_DIR=/ut-media/include -DMPV_LIBRARY_mpv=/ut-media/lib/libmpv.so -DMPV_HWDEC_DEFAULT=drm,v4l2m2m-copy \
        > /obj/configure.log 2>&1 || { tail -40 /obj/configure.log >&2; exit 1; }
    ninja -C /obj wiliwili > /obj/build.log 2>&1 || { tail -40 /obj/build.log >&2; exit 1; }
    if [ "$TYPE" = release ]; then
        aarch64-linux-gnu-strip --strip-unneeded -o /out/bin/wiliwili /obj/wiliwili
    else
        cp /obj/wiliwili /out/bin/wiliwili
    fi
    # Set after the link: an -rpath with $ORIGIN in the link flags is expanded to nothing by the shell
    # Ninja runs the link in.
    patchelf --set-rpath "\$ORIGIN/../lib" /out/bin/wiliwili
    cp -a /src/resources /out/
    # The libraries the program needs, followed through their own needs: our media libraries always,
    # the others when the phone does not have them.
    need() { aarch64-linux-gnu-readelf -d "$1" 2>/dev/null | sed -n "s/.*(NEEDED).*\[\(.*\)\]/\1/p"; }
    find_lib() { for d in /ut-media/lib /usr/lib/aarch64-linux-gnu /lib/aarch64-linux-gnu /usr/aarch64-linux-gnu/lib; do
        [ -e "$d/$1" ] && { echo "$d/$1"; return; }; done; }
    todo=$(need /out/bin/wiliwili) seen=
    : > /out/lib/BUNDLED
    while [ -n "$todo" ]; do
        next=
        for so in $todo; do
            case " $seen " in *" $so "*) continue ;; esac
            seen="$seen $so"
            f=$(find_lib "$so")
            case "$f" in /ut-media/*) ;; *) grep -qxF "$so" /src/scripts/ubuntu-touch/phone-libs.txt && continue ;; esac
            [ -n "$f" ] || { echo "missing in the image and on the phone: $so" >&2; continue; }
            cp -L "$f" /out/lib/ && echo "$so" >> /out/lib/BUNDLED
            next="$next $(need "$f")"
        done
        todo=$next
    done
    for l in /out/lib/*.so*; do [ -f "$l" ] && patchelf --set-rpath "\$ORIGIN" "$l"; done
'
cat > "$OUT/run.sh" <<'EOF'
#!/bin/sh
# wiliwili reads its resources/ from the current folder. SDL2 is told to use Wayland: Lomiri is a
# Wayland compositor, and an X display (Xwayland), if one happens to run, would not draw with libhybris.
export SDL_VIDEODRIVER=${SDL_VIDEODRIVER:-wayland}
cd "$(dirname "$0")" && exec ./bin/wiliwili "$@"
EOF
chmod 755 "$OUT/run.sh"
echo "built: $OUT ($(du -sh "$OUT" | cut -f1)); bundled: $(wc -l < "$OUT/lib/BUNDLED") libraries"
