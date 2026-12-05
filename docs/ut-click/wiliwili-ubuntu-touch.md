# wiliwili on Ubuntu Touch (native Linux ARM64)

wiliwili is a third-party video client for Bilibili with gamepad controls
([xfangfang/wiliwili](https://github.com/xfangfang/wiliwili), GPL-3.0). UTDeck builds it from source as
a native Linux ARM64 program for Ubuntu Touch 24.04: first as one of stage 7's test programs
([stage7-roadmap.md](stage7-roadmap.md), step 7.2), and, per the maintainer (2026-12-01), later as an
Ubuntu Touch click app of its own. This file keeps what that needs in one place.

Terms:
- *click* = Ubuntu Touch's app package (installed from the OpenStore).
- *EGL* = the layer between OpenGL and the window system; the phone registers two EGL drivers: libhybris
  (the Android Adreno driver, used by Lomiri's own apps) and Ubuntu's Mesa (no GPU driver of its own on
  this phone). UTDeck's runtime brings a third, its own Mesa: zink (OpenGL on Vulkan) on Turnip (the open
  Vulkan driver for Adreno).
- *RPATH/RUNPATH* = the folders a program searches first for its libraries, written into the program.

## Why a build from source

wiliwili's own Linux ARM64 builds (v1.6.0) are two flatpaks (OpenGL and OpenGL ES 2) and an AppImage and
`.deb` built for Ubuntu 18.04 on the Nintendo Switch. Ubuntu Touch has no flatpak (and a flatpak also
needs its freedesktop runtime); the Switch `.deb` needs OpenSSL 1.1, libwebp 6 and FFmpeg 4's libraries,
none of which Ubuntu 24.04 has.

## Building

Since 2026-12-05 from this fork, with the scripts in `scripts/ubuntu-touch/` (moved from UTDeck's
`tools/native-build/`; the Docker image no longer builds on UTDeck's Mesa image):

```sh
scripts/ubuntu-touch/build.sh release        # or debug (optimised with debug info, not stripped)
scripts/ubuntu-touch/build.sh debug glfw     # the GLFW build, kept for comparison during phase 1
scripts/ubuntu-touch/push.sh release         # to ~/wiliwili-ut/ on the phone (adb); same arguments
scripts/ubuntu-touch/phone-libs.sh           # only to refresh the committed phone-libs.txt
```

- Source: this working tree, with its submodules (borealis, its UI library, which also carries a
  modified GLFW and an SDL2). Output in `build-ut/wiliwili-<backend>-<type>/`. The phone's library list
  (`phone-libs.txt`) is committed, so building needs no phone. Under UTDeck it was wiliwili v1.6.0
  pinned by commit (`88e5876b`).
- Options: `PLATFORM_DESKTOP`, OpenGL ES 3 (`USE_GLES3`), the system's curl, a unity build, and the
  window backend:
  - **SDL2** (the default since 2026-12-05): `USE_SDL2` with `USE_SYSTEM_SDL2`, the phone's own
    `libSDL2-2.0.so.0` (Ubuntu's 2.30; only `libsdl2-dev`'s files are unpacked in the image, as for
    mpv). `run.sh` sets `SDL_VIDEODRIVER=wayland`.
  - **GLFW** (UTDeck's build, as wiliwili's flatpak recipe): borealis' GLFW with Wayland and X11 (its
    video code includes both GLFW native headers; on the phone GLFW picks Wayland), `USE_EGL`.
  - Desktop OpenGL (UTDeck's `gl3` variant) is gone: it needs Mesa, and the click draws with libhybris.
- Against Ubuntu noble's arm64 libraries with UBports 24.04-2.x's (the phone's own archives).
- **mpv, FFmpeg and libplacebo are our own** (since 2026-12-05, `scripts/ubuntu-touch/build_media.sh`,
  run by `build.sh`, rebuilt only when a version, a patch or the script changes): mpv 0.42 (libmpv only,
  OpenGL render API, PulseAudio), FFmpeg 9.1 (only what Bilibili playback and DLNA casting use, with the
  V4L2 hardware decoders and the patches in `patches/ffmpeg/`), libplacebo 7.387 (OpenGL only). Sources
  checked: FFmpeg's tarball by its SHA-256 (signature checked when pinned), mpv and libplacebo by their
  release commits. Before, Ubuntu's mpv 0.37 and FFmpeg 6.1 were used (and bundled).
- Release builds get `-DNDEBUG` (borealis' desktop toolchain drops CMake's, and wiliwili's release
  defaults, fullscreen for one, depend on it), and `MPV_HWDEC_DEFAULT=v4l2m2m-copy`.
- Output: `bin/wiliwili` (stripped in release; its RUNPATH `$ORIGIN/../lib`, set with `patchelf` after
  the link), `resources/` (wiliwili reads it from the current folder), `lib/` and `run.sh` (starts it
  from its folder).
- Bundled (`lib/`, listed in `lib/BUNDLED`): our media libraries always, and of the rest only what the
  phone lacks (compared with `phone-libs.txt`): 8 libraries, 12 MB of 32 MB (libmpv, FFmpeg's six,
  libplacebo). The phone provides SDL2, libass, dav1d, PulseAudio, OpenSSL 3, curl, WebP, Wayland and
  EGL. Nothing that talks to the GPU is bundled. (With Ubuntu's mpv: 39 libraries, 46 MB of 66 MB.)

## Running (checked on the OnePlus Ace 5, 2026-12-01 and 2026-12-05)

| GPU route | Environment | Result |
| --- | --- | --- |
| libhybris (the phone's default EGL driver) | none, and with Ubuntu Touch's `LD_PRELOAD=/usr/lib/aarch64-linux-gnu/libtls-padding.so` (every app gets it: room for the Android libraries' thread-local storage) | crashes at start (SIGSEGV), after libhybris's note that the old Android allocator (`gralloc.default.so`, hidden by the port behind `/dev/null`) cannot load. Not reproduced on 2026-12-05: the same GLFW build then started and drew (see below) |
| libhybris, **SDL2 build** (2026-12-05, the click's route) | the session's own, started from the Lomiri app grid | **runs**: Adreno 750, OpenGL ES 3.2; touch, controller, video and sound work; 120 fps with the frame cap at 120 |
| UTDeck's Mesa: zink on Turnip | `LD_LIBRARY_PATH=<runtime>/lib/gpu/gl:<runtime>/lib/gpu/loader`, `VK_DRIVER_FILES=<runtime>/lib/gpu/vulkan/icd.json`, `__EGL_VENDOR_LIBRARY_FILENAMES=<runtime>/lib/gpu/gl/egl_vendor.json`, `MESA_LOADER_DRIVER_OVERRIDE=zink` (as `wine-env.sh`) | **runs**: 180 MB, 26 threads; touch and the controller work; a video plays with sound (the maintainer); about 75 fps with the default display wait, about 180 fps without it (`MESA_VK_WSI_PRESENT_MODE=mailbox`, `vblank_mode=0`, as `game-run.sh` gives games), against about 230 for the Windows ARM64 build on the same page |

Started for the tests from adb in the user's systemd (`systemd-run --user`, `WAYLAND_DISPLAY=wayland-0`),
from a test folder (`~/utdeck-probe/native/wiliwili-gles3`). libdecor (window decorations) finds no
plugin and draws none, harmless. wiliwili's hardware decoding setting is off by default (to test later:
the phone's hardware decoders through mpv, H.264, H.265 and AV1).

Why the native build draws fewer frames than the Windows ARM64 one: the Windows build goes Direct3D 11,
DXVK, Vulkan, Turnip; the native one OpenGL ES, zink, Vulkan, Turnip, and zink's translation of OpenGL
into Vulkan is the heavier of the two here. The phone's own GLES driver (libhybris) would leave that layer
out, once it starts. With the display wait (the right default for a video app) 75 fps on a 60/90/120 Hz
panel suggests frames missing refreshes: to look at before a click (zink's presentation through Turnip on
Lomiri). Power not compared yet: Steam was downloading BeamNG.drive on the small cores at the time.

## For a click (later)

- **The GPU route without UTDeck's runtime**: a click cannot rely on UTDeck's Mesa being installed. Either
  libhybris's crash is solved (the phone's own driver, the way Lomiri's apps draw), or the click brings
  zink and Turnip itself (about 30 MB of Mesa), as UTDeck's runtime does.
- **Size**: 66 MB now; the bundle can shrink (FFmpeg's filter dependencies are pulled in by
  `libavfilter`, which mpv links; an mpv built with fewer features needs fewer of them).
- **Confinement**: network, audio, video files, and the gamepad (input devices) as policy groups; whether
  it can be confined or needs to be unconfined like UTDeck is to be checked.
- **Licences**: GPL-3.0 (wiliwili), with the bundled libraries' licences and source links.

## Events

- 2026-12-01: built (the gles3 variant) and run on the Ace 5 through UTDeck's Mesa; libhybris crashes.
  The maintainer: keep it documented, it becomes a click later.
- 2026-12-01: touch, controller, video with sound confirmed by the maintainer; 75 fps with the display
  wait, about 180 fps without it (the Windows ARM64 build about 230: zink's extra translation).
- 2026-12-01: added to UTDeck's library as one of the user's own programs (app 0.3.74, from
  `Documents/UTDeck/Games/wiliwili-linux-arm64`): runs through UTDeck's Mesa with the overlay; about 75 fps
  with its vsync (Lomiri's late frame callback, UTDeck's stage 6.3 F12); a frame limit paces it evenly.
- 2026-12-05: moved to the fork (alpha-liu-01/wiliwili): the build scripts in `scripts/ubuntu-touch/`, a
  Docker image of its own. The GLFW build reproduced UTDeck's (same binary size, same 39 libraries).
  The click takes the libhybris route, with SDL2 as the window backend (the phone's own SDL2); the SDL2
  build links and bundles the same 39 libraries, not yet run on the phone.
- 2026-12-05: the SDL2 build draws with libhybris (the phone's Adreno driver), started from the Lomiri
  app grid: touch, controller, video and sound work, 120 fps with the frame cap at 120 (the maintainer).
  Sound needed a wiliwili fix: on mpv 0.37 the main DASH audio URL was dropped for the backup, which got
  HTTP 403 (details in roadmap.md, phase 1).
