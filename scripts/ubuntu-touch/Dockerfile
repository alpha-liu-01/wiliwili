# Cross-build environment for wiliwili on Ubuntu Touch 24.04 (arm64).
#
# Host: amd64 Ubuntu 24.04. Target libraries: arm64, from the archives the phone itself uses, Ubuntu
# noble (ports.ubuntu.com) and UBports 24.04-2.x (repo.ubports.com, pinned above Ubuntu, as on the
# phone).
#
# Build:  docker build -t wiliwili-ut-cross scripts/ubuntu-touch   (build.sh does this)

FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive LANG=C.UTF-8

# amd64 from archive.ubuntu.com, arm64 from ports.ubuntu.com.
RUN sed -i 's/^Types: deb$/Types: deb\nArchitectures: amd64/' /etc/apt/sources.list.d/ubuntu.sources \
 && printf '%s\n' \
      'Types: deb' 'Architectures: arm64' 'URIs: http://ports.ubuntu.com/ubuntu-ports/' \
      'Suites: noble noble-updates noble-security' 'Components: main universe restricted multiverse' \
      'Signed-By: /usr/share/keyrings/ubuntu-archive-keyring.gpg' \
      > /etc/apt/sources.list.d/ubuntu-ports.sources \
 && dpkg --add-architecture arm64

# UBports 24.04-2.x, as on the phone.
COPY ubports.gpg /etc/apt/trusted.gpg.d/ubports.gpg
RUN echo 'deb [arch=amd64,arm64] http://repo.ubports.com/ 24.04-2.x main' > /etc/apt/sources.list.d/ubports.list \
 && printf '%s\n' 'Package: *' 'Pin: release o=UBports,a=24.04-2.x' 'Pin-Priority: 2000' \
      > /etc/apt/preferences.d/ubports.pref

# Host tools: the cross compilers, CMake, Meson and Ninja, git (the builds read versions from git),
# patchelf (RUNPATH of the program and bundled libraries), wayland-scanner (GLFW's Wayland protocols,
# for the GLFW comparison build only), Python (libplacebo generates its OpenGL loader with it), the
# host C compiler (FFmpeg builds a few tools for the build machine).
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates git cmake meson ninja-build pkgconf file patchelf python3 make gcc libc6-dev \
      crossbuild-essential-arm64 libwayland-bin wayland-protocols \
 && rm -rf /var/lib/apt/lists/*

# UBports' click tool, to package the click (build_click.sh).
RUN apt-get update && apt-get install -y --no-install-recommends click \
 && rm -rf /var/lib/apt/lists/*

# Target libraries (arm64).
# - SDL2, the window backend: the phone's own (Ubuntu's libsdl2, also on the phone), so nothing to bundle.
# - mpv, FFmpeg and libplacebo are our own builds (build_media.sh), not Ubuntu's. What they link from
#   the phone: OpenSSL, zlib, dav1d (AV1 in software), libass, PulseAudio, libdrm (FFmpeg's DRM frames).
# - libsdl2-dev, libass-dev and libpulse-dev: only their files are unpacked (headers, the link), not
#   installed: installing them pulls the development packages of GLib, which want an arm64 Python that
#   cannot sit beside the host's. libass and libpulse get small pkg-config files of their own (pkgconfig/,
#   in /opt/ut-pc); SDL2's own files work as they are.
# - The GLFW comparison build (build.sh ... glfw) also needs Wayland, X11 (wiliwili's video code includes
#   both GLFW native headers), libdecor and D-Bus.
RUN apt-get update && apt-get install -y --no-install-recommends \
      libsdl2-2.0-0:arm64 libass9:arm64 libpulse0:arm64 \
      libcurl4-openssl-dev:arm64 libwebp-dev:arm64 libssl-dev:arm64 zlib1g-dev:arm64 libdav1d-dev:arm64 \
      libdrm-dev:arm64 \
      libegl-dev:arm64 libgles-dev:arm64 \
      libdbus-1-dev:arm64 libwayland-dev:arm64 libxkbcommon-dev:arm64 libdecor-0-dev:arm64 \
      libx11-dev:arm64 libxrandr-dev:arm64 libxinerama-dev:arm64 libxcursor-dev:arm64 libxi-dev:arm64 \
      libxext-dev:arm64 \
 && cd /tmp && apt-get download libsdl2-dev:arm64 libass-dev:arm64 libpulse-dev:arm64 \
 && for d in libsdl2-dev_*_arm64.deb libass-dev_*_arm64.deb libpulse-dev_*_arm64.deb; do \
      dpkg-deb -x "$d" / && rm "$d"; done \
 && rm -rf /var/lib/apt/lists/*
COPY pkgconfig/ /opt/ut-pc/
