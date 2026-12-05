# Roadmap: wiliwili as a native Ubuntu Touch click

Goal: wiliwili installed from the OpenStore on Ubuntu Touch 24.04, drawing through the phone's own GPU
driver (libhybris), with hardware video decoding, and the Ubuntu Touch support merged upstream
([xfangfang/wiliwili](https://github.com/xfangfang/wiliwili)) rather than kept as a private fork.

Decided (2026-12-04): **the libhybris route.** No bundled Mesa, no dependency on UTDeck.

Background: [wiliwili-click.md](wiliwili-click.md) (what is left) and
[wiliwili-ubuntu-touch.md](wiliwili-ubuntu-touch.md) (the technical record from UTDeck's stage 7.2).

Terms: *libhybris* = the layer that lets Linux programs use the phone's Android drivers (here the Adreno
OpenGL ES driver); *click* = Ubuntu Touch's app package; *confined* = the app runs under AppArmor with
only the permissions its manifest asks for.

## Phases at a glance

| # | Phase | Done when |
| --- | --- | --- |
| 0 | Build from this fork | the stage 7.2 binary builds from this repository, not UTDeck's (done) |
| 1 | Draw with libhybris | the UI draws on the Ace 5 with the phone's own driver, started from Lomiri (done) |
| 2 | Video on libhybris | software-decoded video plays smoothly; frame pacing measured (done: 120 fps UI with vsync, no drops at 1080p; audio details left) |
| 3 | Hardware decoding | H.264/H.265 decode on the phone's `msm_vidc` decoder through mpv; measured (done: H.264, H.265, AV1, zero copy; a power measurement left) |
| 4 | Phone fit | orientation, on-screen keyboard, suspend, screen blanking, config paths (done) |
| 5 | The click | installable click (unconfined: the controller and the decoder), licences in order (done) |
| 6 | Upstream | the changes merged upstream in small PRs; name and icon cleared with the author |
| 7 | Release | listed in the OpenStore, updated with upstream releases |

Phases 0 to 3 are mostly in order. Phase 4 can start once phase 1 is done. Phase 6 runs alongside
from the start: talk to the author early, and send each piece as soon as it stands on its own.

## Phase 0: build from this fork

Status (2026-12-05): done apart from the clickable question.
- `scripts/ubuntu-touch/` builds from the working tree with a self-contained Docker image (no UTDeck
  image underneath): `build.sh [release|debug] [sdl2|glfw]`, `push.sh` (to the phone over adb), and
  `phone-libs.sh`.
- `phone-libs.txt` is committed (2076 libraries, the same as UTDeck's list), so a build needs no phone.
- The GLFW build first reproduced UTDeck's exactly: same binary size, same 39 bundled libraries, 66 MB.
- Then switched to **SDL2**, the phone's own `libSDL2-2.0.so.0` (Ubuntu's 2.30, nothing bundled). Still 39
  bundled libraries and 66 MB; no GLFW in the program. GLES 3 only: desktop OpenGL (the old `gl3`
  variant) needs Mesa, so it was dropped. The GLFW build stays as a comparison while phase 1 is open.
- The debug build (debug info, not stripped) is ready for phase 1.

- Move `build-wiliwili.sh`, the cross-build Dockerfile and `phone-libs.sh` from UTDeck into this repository
  (for example `scripts/ubuntu-touch/`), building from the working tree instead of a pinned clone.
- Add a debug variant (unstripped, `RelWithDebInfo`): phase 1 needs real backtraces.
- Branches: `yoga` follows upstream; the Ubuntu Touch work happens on a branch of its own. Each upstream
  PR is a topic branch off `upstream/yoga`. borealis is a submodule (`xfangfang/borealis`), so changes
  there need a borealis fork and a PR of their own.
- Later, possibly: switch to **clickable** (Ubuntu Touch's standard build tool, Docker images per
  framework). Upstream's CI and OpenStore reviewers know it, and it builds the click too. Check
  whether its 24.04 arm64 image can provide libmpv; if not, keep our Docker image and only package
  with clickable.

## Phase 1: draw with libhybris

**Done (2026-12-05).** The SDL2 build draws with the phone's own driver. Started from the Lomiri app
grid, touch, the controller, video and sound work, at 120 fps with the frame cap at 120 (checked by the
maintainer). No backtraces or debugging of the hybris stack were needed: the window backend was the
problem, and SDL2 avoids it.

- wiliwili logs `GL Vendor: Qualcomm`, `Adreno (TM) 750`, `OpenGL ES 3.2 V@0762.41`. Its memory map
  shows the whole stack: libglvnd → `libEGL_libhybris` → libhybris' `eglplatform_wayland` → the vendor's
  `libEGL_adreno`/`libGLESv2_adreno`, with the phone's SDL2 2.30 and the bundled `libmpv`.
- Lomiri starts it unconfined, with the session's environment (`LD_PRELOAD=libtls-padding.so`,
  `GLIBC_TUNABLES=glibc.rtld.optional_static_tls=4096`, `SDL_VIDEODRIVER=wayland,x11`,
  `PULSE_PROP=media.role=multimedia`): the same as `systemd-run --user` over adb.
- The window is portrait and fills the screen below Lomiri's status bar (1264×2652). Landscape is phase 4.
- The gralloc message (`dlopen failed: ... gralloc.default.so`) is printed by every build: noise.
- **No sound at first, fixed in wiliwili** (`video_view.cpp`, `genExtraUrlParam`). wiliwili hands mpv
  the DASH audio as `audio-file=<main>,audio-file=<backup>` in `loadfile`'s per-file options. mpv 0.37
  (client API 2.2, Ubuntu 24.04's) keeps only the last value of a repeated key, so it loaded only the
  backup, which Bilibili's Akamai mirror refused (HTTP 403); the video played without audio (`audio=eof`
  in mpv's log). Now the main URL goes as `audio-files-append` (the option `audio-file` stands for), the
  backups as `audio-file`: checked on the phone with test tones, both load and the main one is chosen.
  Not specific to Ubuntu Touch: any build on an mpv this old loses the main audio URL. An upstream PR.
- To phase 4: some titles show boxes (□) for characters the built-in font lacks.
- Testing notes:
  - `push.sh` installs a launcher, so each test build appears in the app grid as
    "wiliwili (<backend> <type>)". Its log, with mpv's verbose log (`-d -t`), goes to the journal:
    `journalctl --user -t wiliwili-ut-<backend>-<type>`.
  - Use the phone's own screenshots: `mirscreencast` frames show the app shifted and cropped while
    the screen itself is right.
  - The phone drops off USB (adb) after large pushes, or when it locks. After a rebuild, push only
    `bin/wiliwili` if nothing else changed.

GLFW, for the record: the 2026-12-01 crash did not come back. Started the same way (`systemd-run
--user`, the same session environment) on 2026-12-05, the GLFW build creates the same Adreno GLES 3.2
context, builds the home page and was still running after 8 seconds; its look was not checked. The
earlier crash was probably down to how it was started then; not pursued, since SDL2 is the backend now.
Its log adds reasons for SDL2: GLFW counts the touch panel as a joystick (GUID
`...746f75636870616e656c...`, "touchpanel"), and on Mir's Wayland it cannot set the window icon or
position or make a window floating.

## Phase 2: video on libhybris

- Software-decoded playback through mpv's render API into borealis' framebuffer on Adreno GLES.
- Measure the 75 fps question again: zink is gone, so it may disappear. Look at swap interval, missed
  refreshes and stutter in 30/60 fps video, on the 60/90/120 Hz panel.
- Danmaku (the scrolling comments) on top of video; live streams.
- Sound through PulseAudio: works (phase 1). mpv tries PipeWire first (its client library is on the
  phone, its server is not running) and falls back to PulseAudio. Still to check: the volume keys,
  headphones, and whether Lomiri's media controls see it.

## Phase 3: hardware decoding

### What the phone's decoder can do (2026-12-05)

Probed with V4L2 ioctls from Python, as the `phablet` user (no root):

- `/dev/video32` is Qualcomm's decoder (`msm_vidc_driver`, `msm_vidc_decoder`), `/dev/video33` the
  encoder. The decoder takes **H.264, H.265, VP9, HEIC and AV1** (`AV10`): the hardware does AV1 (the
  earlier "no AV1" was only FFmpeg 6.1 having no AV1 wrapper). It gives `Q08C` (Qualcomm's compressed
  UBWC layout), **NV12** and NV21.
- **FFmpeg's `v4l2m2m` cannot work with it as it is**: FFmpeg only uses `MMAP` buffers; the driver hands
  them out (`REQBUFS` and `QUERYBUF` succeed) but cannot map them (`mmap`: `ENODEV`), so mpv's
  `v4l2m2m-copy` fails with `output buffer[0] initialization (Cannot allocate memory)`.
- **`DMABUF` buffers work.** `/dev/dma_heap/system` is open to every user. A minimal stateful decoder
  in Python (dma-bufs from that heap for the stream and the frames) decoded every frame of each test
  stream, with correct pictures (compared with FFmpeg's own decode). Two things the driver insists on:
  the stream format must carry the picture size (0×0 makes `STREAMON` fail with `EINVAL`, nothing in
  the kernel log), and it pads the picture to 16 lines (1920×1088, 3840×2176; NV12, stride = width).
- Reading a decoded 1080p frame (3 MB) back from its dma-buf: 3-5 ms in Python; a copy path is cheap.

Test streams made with FFmpeg (`testsrc2`), 10 s each; CPU seconds used for those 10 s:

| Stream | Software (bundled mpv, untimed) | Hardware (the Python decoder) |
| --- | --- | --- |
| 1080p60 H.264, 6 Mb/s | 826 fps, 3.2 s CPU | 821 fps, 0.30 s CPU |
| 1080p60 H.265, 4 Mb/s | 488 fps, 5.5 s | 1025 fps, 0.28 s |
| 4K30 H.265, 12 Mb/s | 160 fps, 11.2 s | 308 fps, 0.27 s |
| 1080p60 AV1, 3 Mb/s | 193 fps, 8.6 s | 745 fps, 0.35 s |

Hardware decoding takes 10-40 times less CPU (the Python figures include the script's own work).

For comparison, real playback in wiliwili with software decoding (1080p+ H.264, quality 112, vsync on,
the cable out): no dropped frames, wiliwili 71 % of one core, GPU 54 % busy at 231 MHz, 2.5 W for the
whole phone, screen included.

### Hardware decoding in wiliwili (2026-12-05)

Our own FFmpeg 9.1, mpv 0.42 and libplacebo 7.387 (`scripts/ubuntu-touch/build_media.sh`: 12 MB of
libraries; the bundle went from 66 MB and 39 libraries to 32 MB and 8), with five FFmpeg patches in
`scripts/ubuntu-touch/patches/ffmpeg/`, each written for upstream:

1. DMABUF buffers from the system DMA heap when the driver cannot map its own (msm_vidc's `MMAP`
   buffers fail `mmap` with `ENODEV`); drivers that can map theirs keep the old path.
2. An `av1_v4l2m2m` decoder, with both stateful AV1 fourccs: upstream Linux's `AV01`, Qualcomm's `AV10`.
3. A capture format FFmpeg can read: msm_vidc offers its compressed `Q08C` first and makes it the default.
4. Restarting the capture queue when the driver refuses `V4L2_DEC_CMD_START` after a source change
   (msm_vidc does).
5. Flushing (seeking), the end of a stream (no endless wait after the `LAST` buffer), and replaying
   after a drain: msm_vidc resumes only with `V4L2_DEC_CMD_START`, which it accepts only once the drain
   has delivered its `LAST` buffer and while its queues still stream.

wiliwili: a CMake setting `MPV_HWDEC_DEFAULT` (hardware decoding on by default with that method;
`v4l2m2m-copy` in this build), and a `-copy` method is kept when the mirror filter needs copies.

With the test streams through mpv (`hwdec=v4l2m2m-copy`, the copy included), CPU time per 10 s of
1080p60: H.264 0.5 s (software 3.3 s), H.265 0.5 s (5.5 s), AV1 0.6 s (8.2 s); 4K30 H.265 0.3 s (11.2 s).
Seeking and replaying after the end work for all of them (AV1 needed the drain wait of patch 5).

In wiliwili (the maintainer, 2026-12-05): H.264, H.265 and AV1 play with sound, seeking works, the
volume keys work.

Testing notes: the decoder reports nothing in the kernel log at its default level, but its refusals
are logged (`msm_vidc_..._state: (CMD_START) not allowed, sub_state (...)`) and name the state.
`V4L2_DEC_CMD_START` is 0 (2 is `PAUSE`: "invalid cmd 0x2"). Long tests run on the phone as a user
service (`systemd-run --user`), so a USB reset does not end them.

### Zero-copy (integrated 2026-12-05)

The copy path copies each decoded frame from its dma-buf into memory, and mpv uploads it to the GPU
again. The phone's EGL cannot import dma-bufs (no `EGL_EXT_image_dma_buf_import`), so mpv's own
zero-copy route (`drmprime`) is closed; Android's way works instead:

1. libhybris' gralloc (`libgralloc.so.1`, `hybris_gralloc_allocate`; `eglHybrisCreateNativeBuffer`
   fails for every format) allocates Qualcomm video NV12 buffers (format `0x7FA30C04`, usage texture +
   video decoder): 3,133,440 bytes for 1080p, stride 1920, height 1088, exactly the decoder's layout.
   The handle has 2 dma-bufs (pixels, metadata) and 26 ints.
2. The decoder takes the pixel dma-buf as a `DMABUF` capture buffer and decodes into it.
3. `eglHybrisCreateRemoteBuffer` and `eglCreateImageKHR` (`EGL_NATIVE_BUFFER_ANDROID`) make an EGLImage
   of it, sampled as `GL_TEXTURE_EXTERNAL_OES`: the GPU converts YUV to RGB itself.

In the build:
- FFmpeg patch 6: the V4L2 decoders offer `DRM_PRIME` output with a frame pool from the application
  (`AV_CODEC_HW_CONFIG_METHOD_HW_FRAMES_CTX`, DRM device type); the pool's dma-bufs become the capture
  buffers. FFmpeg is now built with libdrm (the phone has it) for the DRM frame type.
- mpv patch 1 (`patches/mpv/`): pool parameters for wrapper decoders without a hwaccel (from the
  stream), and the V4L2 wrappers keep their `v4l2m2m-copy` method next to the new `drm` one.
- mpv patch 2: the `hybris` hwdec: fills the pool with gralloc buffers, maps frames to EGLImages (one
  per buffer, kept), loads libhybris at run time (no build dependency; inactive elsewhere).
- wiliwili: `MPV_HWDEC_DEFAULT=drm,v4l2m2m-copy` (zero copy first); the mirror filter uses the list's
  `-copy` methods.

Found on the way:
- **libhybris closes the descriptors given to `eglHybrisCreateRemoteBuffer`** with the buffer. Passing
  the buffer's own made the decoder's next `QBUF` fail (`EINVAL`), and in mpv ended in an IOMMU fault
  that took the video core down (`arm-smmu ... context fault from ...vidc`, firmware "system error",
  `CORE_DEINIT`; it comes back with the next session). The interop passes copies.
- **Colours**: the GPU converts with the colour space in the buffer's gralloc metadata, BT.601 by
  default, so BT.709 video came out wrong (75% bars: green 222 became 255). EGL's YUV hints are accepted
  but ignored. The interop writes the stream's colour space into Qualcomm's metadata (`MetaData_t` in
  `QtiGrallocPriv.h`: color aspects at +0x28, `isStandardMetadataSet[DATASPACE]` at +0x71c4+17; the
  layout recognised by the buffer's name at +0x60c0) before the import: the bars then match mpv's own
  conversion within 1-3 levels.

Measured with `probe/mpv-render.py` (mpv's render API into a GLES pbuffer, as wiliwili uses it; CPU of
the whole test process, its Python loop included), 5 s each:

| Clip | Copy | Zero-copy |
| --- | --- | --- |
| 1080p60 H.264 | 47 % of a core | 20 % |
| 1080p60 H.265 | 46 % | 20 % |
| 1080p60 AV1 | 52 % | 25 % |
| 4K30 H.265 | 50 % | 13 % |

**AV1's repeated timestamps (fixed 2026-12-05, FFmpeg patch 7).** msm_vidc returns an empty capture
buffer (0 bytes, `PFRAME`, the packet's timestamp) for every AV1 frame it decodes but does not show
(SVT-AV1 and other encoders use such hidden reference frames: 299 for a 600-frame clip). FFmpeg turned
each into a frame: stale pictures with repeated timestamps (mpv's "Invalid video timestamp", about 80
drops in 5 s). They now go straight back to the driver, and the decoder takes more input instead of
waiting (waiting cut AV1 decoding from 725 to 217 fps). In a drain, an empty buffer no longer ends it
unless flagged `LAST` (once the driver is known to send empty buffers for hidden frames): otherwise
the last frames were lost and replaying after the end failed. Found with the prototype decoder, whose
timestamps came back complete and in order: the driver was right, FFmpeg was not.

Still open: 10-bit (HDR) streams: the decoder's capture formats for them are not handled, so mpv falls
back to software.

## Phase 4: phone fit

- **Fullscreen: done (2026-12-05).** Lomiri honours `xdg_toplevel.set_fullscreen` (the window gets the
  whole 2780×1264, no top bar), but two things kept wiliwili from asking: borealis' desktop toolchain
  drops `-DNDEBUG` from release builds, and wiliwili defaults to fullscreen only with it (`build.sh`
  now passes it); and SDL 2.30 drops the fullscreen a window was created with when the compositor's
  first configure does not say fullscreen, without ever asking (Mir's does not). borealis' SDL backend
  now asks once more once the window is configured (a borealis change: its own fork and PR).
- **Wayland protocols Lomiri offers** (Mir 1.8, from `WAYLAND_DEBUG`): `xdg_wm_base` (and
  `zxdg_shell_v6`, `wl_shell`), `qt_windowmanager`, `android_wlegl`, and the core ones. No text-input,
  idle-inhibit or decoration protocols: the on-screen keyboard and screen blanking below need another
  way than SDL's Wayland code.
- **Landscape: done (2026-12-05).** `X-Lomiri-Supported-Orientations=landscape` in the `.desktop` file
  (Lomiri's own landscape apps declare it the same way); the test launcher (`push.sh`) has it, the click
  will. wiliwili stays landscape with the phone upright.
- **Missing characters: done (2026-12-05).** borealis' desktop font loader had system fallback fonts
  for Windows, macOS and Android, none for Linux; titles' styled letters, Hangul and rarer Han showed
  as boxes. borealis commit "desktop font loader: CJK and symbol fallback fonts" adds the usual distribution paths: Noto CJK, Droid Sans Fallback,
  WenQuanYi for CJK, Symbola and DejaVu Sans for symbols (the phone has Droid Sans Fallback,
  WenQuanYi and Symbola).
- **On-screen keyboard: done (2026-12-05).** Mir offers no text-input protocol, so SDL cannot reach
  Lomiri's keyboard. borealis commit "SDL backend: maliit's on-screen keyboard ..." (`sdl_maliit.cpp`) talks to maliit, Lomiri's keyboard
  service, over its own D-Bus protocol, as Qt apps do: the server's address from the session bus
  (`org.maliit.server`, `org.maliit.Server.Address.address`), a peer-to-peer connection, an input
  context object for the keyboard's calls (`commitString`, `updatePreedit`, `keyEvent`, ...), and
  `activateContext` / `updateWidgetInformation` / `showInputMethod` when wiliwili's text dialog opens.
  The keyboard's input becomes SDL text and key events, so the dialog is unchanged. The keyboard shows
  only for the focused app's window: a test client without a window saw it open and close at once.
  Checked by the maintainer: the keyboard shows in wiliwili's search, typing works.
- **Background playback (decided 2026-12-05)**: Lomiri suspends apps that are not in front. No
  lifecycle exception in the click: users who want audio to go on rely on UT Tweak Tool's "prevent app
  suspension", which keeps the click confinable.
- **Screen blanking**: wiliwili asks to keep the screen on while a video plays; SDL passes it to
  `org.freedesktop.ScreenSaver.Inhibit` (Mir has no idle-inhibit protocol), but Lomiri's
  `org.freedesktop.ScreenSaver` has no `Inhibit` method ("UnknownMethod"; it has `GetActive`, `Lock`,
  `SimulateUserActivity` ...), so the request was lost and the phone slept after its timeout during
  playback (the maintainer, 2026-12-05). Ubuntu Touch's own way is repowerd's
  `com.canonical.Unity.Screen.keepDisplayOn` / `removeDisplayOnRequest` (system bus; the request ends
  with the connection). the same borealis commit also calls those (`disableScreenDimming`). To check on the
  phone; for a confined click, the AppArmor policy must allow it.
- **Paths**: config and cache under the click's own folders (`~/.config/<app id>/`,
  `~/.cache/<app id>/`), resources found from the click's install folder, not the current directory
  (`CUSTOM_RESOURCES_DIR`, or the `-DINSTALL=ON` layout). With the click (phase 5).
- **Controller**: SDL reads `/dev/input/event*` (with udev for hotplug), which confinement blocks.
  Check what a confined app can still see; if nothing, the controller only works unconfined, or
  touch-only when confined.

## Phase 5: the click

**Done (2026-12-05).** The click builds, installs, upgrades and is removed cleanly; the maintainer
checked it in use (login, playback in all three codecs, keyboard, screen on, controller).

- **Package**: `wiliwili.alphaliu01` (decided by the maintainer: the developer part without dashes, as
  their other apps). Version: wiliwili's last tag plus the commits since (`1.6.0.N`).
- **Unconfined** (decided 2026-12-05). Confined apps cannot use a controller at all: the AppArmor
  template (`ubuntu-sdk`, policy 2404.2) has `audit deny /dev/input/** rw` and denies `/run/udev/data`.
  Hardware decoding would also need `/dev/video*` read-write (only the `camera` policy group has it;
  `video` is read-only) and `/dev/dma_heap/system` (no group: an extra `read_path`, reviewed by hand).
  So: `template: unconfined`, with the `audio`, `keep-display-on` and `networking` groups, as UTDeck.
  The OpenStore reviews unconfined apps by hand; the reasons are the controller and the decoder.
- **Files** (`scripts/ubuntu-touch/click/`): `manifest.json.in` (framework `ubuntu-touch-24.04-2.x`,
  arm64), `wiliwili.apparmor`, `wiliwili.desktop` (landscape, `Exec=run.sh`, which starts wiliwili
  from its folder), the icon from `resources/icon/icon.png`.
- **Settings folder**: under Lomiri, `APP_ID` is `<package>_<app>_<version>`; wiliwili then keeps its
  settings in `~/.config/<package>/` (`~/.config/wiliwili.alphaliu01/`), as Ubuntu Touch apps do.
  Other runs keep `~/.config/wiliwili/`. A new install starts logged out.
- **Licences**: `LICENSE` (wiliwili, GPL-3.0) and `licenses/`: FFmpeg (built LGPL-3.0,
  `--enable-version3`), mpv, libplacebo, borealis and its libraries, the other submodules, and a
  `README.md` listing what is bundled, built in or taken from the phone, with source links and our
  patches. To look at with upstream: mongoose is GPL-2.0 (or commercial), wiliwili GPL-3.0.
- **Description** names the source and commit, and says that, like upstream, wiliwili reports
  anonymous usage statistics (Google Analytics).
- **Size**: 18 MB click, 32 MB installed.
- **Scripts**: `build_click.sh` (release build, then `click build` with UBports' click tool in the
  image) and `install_click.sh` (over adb, through Lomiri's click service, `com.lomiri.click.Install`,
  as the OpenStore app does).
- Checked on the phone (2026-12-05): installs, starts from Lomiri, AppArmor label
  `wiliwili.alphaliu01_wiliwili_1.6.0.5 (unconfined)`, runs from `/opt/click.ubuntu.com/...`, settings
  in `~/.config/wiliwili.alphaliu01/`.
- **Lifecycle**, checked over adb through Lomiri's click service (`com.lomiri.click.Install` /
  `Remove`), as the OpenStore app does:
  - upgrade 1.6.0.5 → 1.6.0.7: the old version removed, `current` and the `.desktop` and AppArmor
    entries moved to the new one, the settings untouched (same checksum, still logged in), the app
    starts unconfined from the new folder;
  - removal: the program, its `.desktop` entry and AppArmor profile gone; the settings folder stays,
    as Ubuntu Touch keeps app data; reinstalling picks it up again.
- To do in phase 7: the OpenStore listing text and screenshots.

## Phase 6: upstream (alongside everything else)

borealis (2026-12-05): wiliwili's submodule points at the maintainer's fork,
https://github.com/alpha-liu-01/borealis, branch `ubuntu-touch` (`.gitmodules`), on top of
upstream's `5f08b286`: three commits (fullscreen once configured; Linux fallback fonts; maliit
keyboard and Ubuntu Touch's keep-the-screen-on). They become the PRs to `xfangfang/borealis`; once
merged, the submodule goes back to upstream.

- **Early**: open an issue or discussion with xfangfang. Explain the plan, ask whether an Ubuntu Touch
  build is welcome upstream, and ask about using the name and icon in the OpenStore.
- Send small PRs that each stand on their own:
  0. **Ready**: the audio fix from phase 1 (`genExtraUrlParam`: the main DASH audio URL is lost on mpv
     0.37 and older). Independent of Ubuntu Touch; a topic branch off `upstream/yoga`.
  1. borealis fixes found in phases 1 and 4 (to `xfangfang/borealis`);
  2. platform bits in wiliwili (config paths, the hwdec choice, any `#ifdef` for Ubuntu Touch),
     designed to be harmless on other platforms;
  3. the build scripts and click packaging (`scripts/`), with a CI workflow producing the click as a
     release artifact, like the flatpak and AppImage ones.
- Avoid a long-lived fork: everything that is not upstream yet is a cost at every upstream release.

## Phase 7: release and upkeep

- OpenStore listing (description, screenshots, licence, source link).
- Update with each upstream release: rebuild, smoke test, publish. CI makes this cheap.
- A second Ubuntu Touch phone with a different GPU or decoder, to see what is specific to the Ace 5.

## Decisions

Made (2026-12-05):
- **Window backend: SDL2** (first GLFW, changed the same day after research), the phone's own SDL2.
  Why SDL2 is the better choice here:
  - SDL2 on Wayland is the route other Ubuntu Touch apps and games already take to libhybris's EGL.
  - The phone ships it (2.30), so nothing to bundle, and the version follows the system's updates.
  - It already has what phase 4 needs and GLFW lacks: the on-screen keyboard (`text-input-v3`),
    screen-blanking inhibit, touch events, and controller mappings (SDL's database).
  - borealis supports it already (`USE_SDL2`, used on Android, iOS, PS4 and PSVita), and wiliwili's
    mpv code handles it: no new backend code, and nothing new for upstream to review there.
  - Against: upstream's Linux desktop builds use GLFW, so the SDL2 path is less tested on desktop Linux;
    and mpv gets no Wayland display from it (only needed for VA-API, which this phone does not have).
- **Landscape only.** wiliwili's UI is not designed for portrait.
- **Build tooling: whichever works better** (clickable or our own Docker image), decided by trying.
- **Slimmer mpv/FFmpeg of our own: yes, if it helps** (size, fewer libraries, or decoding).

Open:
- Confined or unconfined: to be decided after phases 3 and 4 (the controller's `/dev/input`, the
  decoder's `/dev/video*`).
