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
| 1 | Draw with libhybris | the UI draws on the Ace 5 with the phone's own driver, started from Lomiri |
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

## Phase 1: draw with libhybris (the hard part)

Today: the GLFW build crashes (SIGSEGV) at start, right after libhybris says `gralloc.default.so` cannot
load. The SDL2 build has not been run on the phone yet.

1. **Run the SDL2 build** (`push.sh release sdl2`, then `run.sh`). If it draws, the GLFW crash is only
   worth a note. If it also crashes, carry on below with both builds: where they crash in the same place,
   the cause is not the window backend.
2. **Get a backtrace.** Debug build, `gdb` (or `catchsegv`) on the phone. Find which layer crashes:
   the backend's start, `eglInitialize`, context creation, the first `eglSwapBuffers`, nanovg, or mpv's
   render context (`mpv_render_context_create`).
3. **Check the environment.** The gralloc message may be noise that every app prints: compare with a
   Lomiri app's log. Tests so far ran from `systemd-run` over adb, and an app started by Lomiri may get
   a different environment (EGL platform, `LD_PRELOAD`, hybris variables). Start it through a `.desktop`
   file in `~/.local/share/applications` as well, and diff the two environments.
4. **Likely suspects**, roughly from most to least likely:
   - **The wrong `libwayland-egl.so.1`** (Ubuntu's instead of libhybris's), or a bundled library
     clashing with the hybris stack. Check `lib/BUNDLED` and `LD_DEBUG=libs`.
   - **libglvnd picking the wrong EGL vendor**, or the backend loading `libEGL.so.1` /
     `libGLESv2.so.2` directly and missing the hybris dispatch.
   - **The GL calls mpv and libplacebo make** when they start on Adreno's GLES (extensions they look
     for, `get_proc_address` results).
   - (GLFW only) **borealis' modified GLFW and libdecor** on Mir's Wayland, and the X11 display GLFW
     hands mpv (`MPV_RENDER_PARAM_X11_DISPLAY`) when it runs on Wayland.
5. **Reduce the problem step by step.** A bare SDL2 + GLES3 window (SDL's own test programs), then
   borealis without mpv, then the full app. Each step that works narrows down where the crash is.

Done when: the UI draws on the Ace 5 with libhybris, started from the Lomiri app grid, with touch and
the controller working.

## Phase 2: video on libhybris

- Software-decoded playback through mpv's render API into borealis' framebuffer on Adreno GLES.
- Measure the 75 fps question again: zink is gone, so it may disappear. Look at swap interval, missed
  refreshes and stutter in 30/60 fps video, on the 60/90/120 Hz panel.
- Danmaku (the scrolling comments) on top of video; live streams.
- Sound through PulseAudio (`ao=pulse`), with the volume keys and headphones.

## Phase 3: hardware decoding

- Route: mpv `hwdec=v4l2m2m-copy` → FFmpeg's `h264_v4l2m2m` / `hevc_v4l2m2m` → `/dev/video32`/`33`
  (`msm_vidc`). The `-copy` path copies decoded frames back to memory; zero-copy into hybris EGL is
  unlikely to work and is not a goal at first.
- **No AV1 hardware decoder on the phone**: prefer H.264/H.265 when hardware decoding is on
  (`VIDEO_CODEC` setting). Consider a sensible default for this platform.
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
