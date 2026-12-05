#!/bin/sh
# Builds wiliwili's own media libraries for Ubuntu Touch 24.04 (arm64), in Docker: libplacebo, FFmpeg
# (with patches/ffmpeg/: the phone's V4L2 hardware decoder, DMABUF buffers, AV1, flushing, DRM_PRIME
# frames from a user pool) and libmpv (with patches/mpv/: zero-copy display of gralloc buffers on
# libhybris). build.sh runs it; it rebuilds only when a version, a patch or this script changed.
#
#   scripts/ubuntu-touch/build_media.sh   -> build-ut/media/   (lib/, include/, pkgconfig; served as /ut-media)
#
# Each is built with only what wiliwili needs, and links the phone's own libraries where it has them
# (OpenSSL, zlib, dav1d, libass, PulseAudio):
# - libplacebo: OpenGL only (no Vulkan, shader compilers or colour management).
# - FFmpeg: what Bilibili playback (and DLNA casting) uses: H.264, H.265, VP9 and AV1 (dav1d) in
#   software, the V4L2 hardware decoders for H.264, H.265, VP9 and AV1; AAC, FLAC, AC-3/E-AC-3 (Dolby),
#   MP3, Opus and Vorbis audio; MP4 (DASH), FLV, HLS, MPEG-TS and Matroska; HTTP(S) through OpenSSL;
#   the filters mpv needs plus hflip (wiliwili's mirror setting).
# - mpv: libmpv only, OpenGL for the render API (plain-gl), PulseAudio, the hybris hwdec (zero copy).
# Sources (checked: FFmpeg's tarball by its SHA-256, mpv and libplacebo by their release commits) are
# kept in build-ut/src/.
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
SRC=$(cd "$HERE/../.." && pwd)
IMAGE=wiliwili-ut-cross

FFMPEG_VERSION=9.1
FFMPEG_SHA256=1a4d394ae63d190a526cd052eb4415c156b5c5e2df37efab41a7de0b8fde2433
MPV_TAG=v0.42.0
MPV_COMMIT=b0841e8c4d156b8403dc1876c4cbd9011eb583f3
LIBPLACEBO_TAG=v7.387.0
LIBPLACEBO_COMMIT=275f7dea27924cdd34ab2e6c20e448b6bc4fab65

CACHE=$SRC/build-ut/src
OBJ=$SRC/build-ut/obj/media
OUT=$SRC/build-ut/media
mkdir -p "$CACHE" "$OBJ"

# Up to date? The stamp covers the versions, the patches, this script and the cross file.
STAMP=$(cat "$0" "$HERE/meson-cross-aarch64.ini" "$HERE"/patches/ffmpeg/*.patch "$HERE"/patches/mpv/*.patch \
    | sha256sum | cut -c1-16)
if [ -f "$OUT/.stamp" ] && [ "$(cat "$OUT/.stamp")" = "$STAMP" ]; then
    echo "media libraries up to date: $OUT"; exit 0
fi

# Sources.
if [ ! -f "$CACHE/ffmpeg-$FFMPEG_VERSION.tar.xz" ]; then
    curl -sSfL -o "$CACHE/ffmpeg-$FFMPEG_VERSION.tar.xz.part" "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz"
    mv "$CACHE/ffmpeg-$FFMPEG_VERSION.tar.xz.part" "$CACHE/ffmpeg-$FFMPEG_VERSION.tar.xz"
fi
echo "$FFMPEG_SHA256  $CACHE/ffmpeg-$FFMPEG_VERSION.tar.xz" | sha256sum -c --quiet - \
    || { echo "ffmpeg-$FFMPEG_VERSION.tar.xz: checksum mismatch" >&2; exit 1; }
clone() {   # clone <dir> <url> <tag> <commit> [--recurse-submodules]
    if [ ! -d "$CACHE/$1/.git" ]; then
        git -c advice.detachedHead=false clone -q --depth 1 --branch "$3" ${5:-} ${5:+--shallow-submodules} "$2" "$CACHE/$1"
    fi
    [ "$(git -C "$CACHE/$1" rev-parse HEAD)" = "$4" ] || { echo "$1: not $3 ($4)" >&2; exit 1; }
}
clone mpv https://github.com/mpv-player/mpv.git "$MPV_TAG" "$MPV_COMMIT"
clone libplacebo https://code.videolan.org/videolan/libplacebo.git "$LIBPLACEBO_TAG" "$LIBPLACEBO_COMMIT" --recurse-submodules
# FFmpeg: a fresh tree with our patches.
rm -rf "$CACHE/ffmpeg"
mkdir -p "$CACHE/ffmpeg"
tar -xf "$CACHE/ffmpeg-$FFMPEG_VERSION.tar.xz" -C "$CACHE/ffmpeg" --strip-components=1
for p in "$HERE"/patches/ffmpeg/*.patch; do
    patch -d "$CACHE/ffmpeg" -p1 -s --no-backup-if-mismatch < "$p"
done
# mpv: a fresh copy of the release with our patches (its git history kept: mpv reads its version there).
rm -rf "$CACHE/mpv-patched"
cp -a "$CACHE/mpv" "$CACHE/mpv-patched"
for p in "$HERE"/patches/mpv/*.patch; do
    git -C "$CACHE/mpv-patched" apply "$p"
done

docker build -q -t "$IMAGE" "$HERE" > /dev/null
rm -rf "$OUT" "$OBJ"; mkdir -p "$OUT" "$OBJ"
docker run --rm -u "$(id -u):$(id -g)" -e HOME=/tmp -v "$CACHE":/src:ro -v "$OBJ":/obj -v "$OUT":/ut-media \
    -v "$HERE":/cfg:ro "$IMAGE" sh -euc '
    export PKG_CONFIG_LIBDIR=/ut-media/lib/pkgconfig:/opt/ut-pc:/usr/lib/aarch64-linux-gnu/pkgconfig:/usr/share/pkgconfig
    J=$(nproc)
    log() { echo "== $1"; }
    fail() { tail -40 "$1" >&2; exit 1; }

    log libplacebo
    meson setup /obj/libplacebo /src/libplacebo --cross-file /cfg/meson-cross-aarch64.ini \
        --prefix=/ut-media --libdir=lib --buildtype=release -Ddefault_library=shared \
        -Dvulkan=disabled -Dopengl=enabled -Dgl-proc-addr=disabled -Dd3d11=disabled \
        -Dglslang=disabled -Dshaderc=disabled -Dlcms=disabled -Dlibdovi=disabled -Dunwind=disabled \
        -Dxxhash=disabled -Ddemos=false -Dtests=false -Dbench=false -Dfuzz=false \
        > /obj/libplacebo.log 2>&1 || fail /obj/libplacebo.log
    meson install -C /obj/libplacebo --strip >> /obj/libplacebo.log 2>&1 || fail /obj/libplacebo.log

    log "FFmpeg"
    mkdir -p /obj/ffmpeg && cd /obj/ffmpeg
    /src/ffmpeg/configure --prefix=/ut-media \
        --enable-cross-compile --cross-prefix=aarch64-linux-gnu- --arch=aarch64 --target-os=linux \
        --pkg-config=pkg-config --enable-shared --disable-static --enable-pic \
        --disable-programs --disable-doc --disable-debug --disable-autodetect --disable-everything \
        --disable-avdevice --enable-version3 \
        --enable-v4l2-m2m --enable-libdrm --enable-openssl --enable-libdav1d --enable-zlib \
        --enable-decoder=h264,hevc,vp9,libdav1d,h264_v4l2m2m,hevc_v4l2m2m,vp9_v4l2m2m,av1_v4l2m2m \
        --enable-decoder=aac,aac_latm,flac,ac3,eac3,mp3,mp3float,opus,vorbis \
        --enable-decoder=pcm_s16le,pcm_s24le,pcm_s32le,pcm_f32le,ass,ssa,subrip,webvtt,mov_text \
        --enable-demuxer=mov,flv,live_flv,hls,mpegts,matroska,aac,mp3,flac,ogg,wav,ac3,eac3 \
        --enable-demuxer=h264,hevc,obu,ass,srt,webvtt \
        --enable-parser=h264,hevc,vp9,av1,aac,aac_latm,flac,ac3,mpegaudio,opus,vorbis \
        --enable-bsf=h264_mp4toannexb,hevc_mp4toannexb,extract_extradata,vp9_superframe_split \
        --enable-bsf=av1_frame_split,av1_frame_merge,aac_adtstoasc,null \
        --enable-protocol=file,http,https,tcp,tls,crypto,hls,data,httpproxy \
        --enable-filter=buffer,buffersink,abuffer,abuffersink,format,aformat,null,anull \
        --enable-filter=aresample,scale,volume,copy,hflip,vflip \
        > /obj/ffmpeg.log 2>&1 || fail /obj/ffmpeg.log
    grep -E "^(Enabled decoders|External libraries)" -A3 /obj/ffmpeg.log | head -12 || true
    make -j$J >> /obj/ffmpeg.log 2>&1 || fail /obj/ffmpeg.log
    make install >> /obj/ffmpeg.log 2>&1 || fail /obj/ffmpeg.log
    aarch64-linux-gnu-strip --strip-unneeded /ut-media/lib/lib*.so.*.*

    log mpv
    meson setup /obj/mpv /src/mpv-patched --cross-file /cfg/meson-cross-aarch64.ini \
        --prefix=/ut-media --libdir=lib --buildtype=release -Ddefault_library=shared \
        -Dlibmpv=true -Dcplayer=false -Dtests=false -Dbuild-date=false -Dgpl=true \
        -Dauto_features=disabled -Dgl=enabled -Dplain-gl=enabled -Dpulse=enabled -Diconv=enabled -Dzlib=enabled -Dhybris=enabled \
        > /obj/mpv.log 2>&1 || fail /obj/mpv.log
    meson install -C /obj/mpv --strip >> /obj/mpv.log 2>&1 || fail /obj/mpv.log
    rm -rf /ut-media/share
'
echo "$STAMP" > "$OUT/.stamp"
echo "built: $OUT ($(du -sh "$OUT/lib" | cut -f1) of libraries)"
