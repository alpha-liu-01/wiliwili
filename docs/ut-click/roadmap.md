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
| 0 | Build from this fork | the stage 7.2 binary builds from this repository, not UTDeck's |
| 1 | Draw with libhybris | the UI draws on the Ace 5 with the phone's own driver, started from Lomiri (done) |
| 2 | Video on libhybris | software-decoded video plays smoothly; frame pacing measured |
| 3 | Hardware decoding | H.264/H.265 decode on the phone's `msm_vidc` decoder through mpv; measured |
| 4 | Phone fit | orientation, on-screen keyboard, suspend, screen blanking, config paths |
| 5 | The click | installable click, confined if at all possible, licences in order |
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

- Route: mpv `hwdec=v4l2m2m-copy` → FFmpeg's `h264_v4l2m2m` / `hevc_v4l2m2m` → `/dev/video32`/`33`
  (`msm_vidc`). The `-copy` path copies decoded frames back to memory; zero-copy into hybris EGL is
  unlikely to work and is not a goal at first.
- **No AV1 hardware decoder on the phone**: prefer H.264/H.265 when hardware decoding is on
  (`VIDEO_CODEC` setting). Consider a sensible default for this platform.
- Today, with hardware decoding on (`auto-safe`), mpv probes VA-API and VDPAU, which this phone does not
  have (`Failed to open VDPAU backend libvdpau_nvidia.so`), and falls back to software decoding.
- Add `v4l2m2m-copy` to wiliwili's hardware decoding choices (`PLAYER_HWDEC`), or a platform default.
- Measure with the test table in [wiliwili-click.md](wiliwili-click.md): dropped frames, CPU, watts,
  30 minutes of battery and temperature, software against hardware.
- If v4l2m2m does not work: Android's MediaCodec through libhybris (as UT's own media stack does), which
  is a lot more work. Only if needed.

## Phase 4: phone fit

- **Orientation and scale**: landscape only (decided 2026-12-05). Ask Lomiri for landscape and
  fullscreen (borealis' SDL backend already does both on Android: `SDL_HINT_ORIENTATIONS`,
  fullscreen); check borealis' scaling at the phone's DPI.
- **Text input** (search, comments): Lomiri's on-screen keyboard through Wayland's text-input protocol.
  borealis' SDL IME already calls `SDL_StartTextInput`, which SDL 2.30 maps to `text-input-v3` on
  Wayland. To check: which text-input version Mir offers, and whether Lomiri's keyboard shows. Logging
  in by QR code needs no keyboard.
- **Lifecycle**: Lomiri suspends apps in the background, so audio-only playback stops. Decide whether
  that is acceptable, or whether to ask for a lifecycle exception.
- **Screen blanking** during playback: borealis calls `SDL_DisableScreenSaver` while video plays; SDL
  uses Wayland's `idle-inhibit` protocol or the D-Bus screensaver interface. Check whether Lomiri honours
  either; if not, ask Ubuntu Touch's display service (repowerd) directly.
- **Paths**: config and cache under the click's own folders (`~/.config/<app id>/`,
  `~/.cache/<app id>/`), resources found from the click's install folder, not the current directory
  (`CUSTOM_RESOURCES_DIR`, or the `-DINSTALL=ON` layout).
- **Controller**: SDL reads `/dev/input/event*` (with udev for hotplug), which confinement blocks. Check what a confined
  app can still see; if nothing, the controller only works unconfined, or touch-only when confined.

## Phase 5: the click

- `manifest.json`, AppArmor profile, `.desktop` file, icon (pending the author's OK, phase 6).
- Confinement: policy groups for `networking`, `audio`, `video` and maybe `content_exchange`, plus the
  video devices for hardware decoding. Only go unconfined if the controller or `/dev/video*` make it
  unavoidable, and then write down why for the OpenStore review.
- Size: 66 MB with 39 bundled libraries. Shrink it with an mpv (and maybe FFmpeg) built with fewer
  features, which drops libavfilter's chain (pocketsphinx, fftw, BLAS, LAPACK…).
- Licences: GPL-3.0 for wiliwili, plus each bundled library's licence and a source link.
- Test installing, upgrading and removing; check that settings survive an upgrade.

## Phase 6: upstream (alongside everything else)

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
