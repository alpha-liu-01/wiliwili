# wiliwili as its own Ubuntu Touch click

Goal: finish the native ARM64 wiliwili (a Bilibili client) as a click anyone can install from the OpenStore,
with smooth video and good battery life.

**Short answer: it already runs (stage 7.2), but only through UTDeck's Mesa, and with software video
decoding.** Three things stand between it and a click: its own GPU route, hardware decoding, and packaging.

The technical record so far is in [wiliwili-ubuntu-touch.md](wiliwili-ubuntu-touch.md) (copied from
UTDeck's docs); the build scripts are in `scripts/ubuntu-touch/`. The plan: [roadmap.md](roadmap.md).

## Where it stands (2026-12-01)

- Built from source against Ubuntu noble's and UBports 24.04's libraries; 66 MB with 39 bundled libraries.
- Runs on the Ace 5 through UTDeck's Mesa (zink on Turnip): touch, controller, video and sound work.
- About 75 fps with the display wait (missed refreshes, to look at), about 180 fps without it.
- With the phone's own OpenGL ES driver (libhybris), it crashes at start.
- Hardware decoding is off (wiliwili's default) and untested.

## The work, in order

1. **Its own GPU route.** A click cannot depend on UTDeck's runtime being installed. Decided
   (2026-12-04): fix the libhybris crash, so it draws like any Lomiri app (smaller, no extra layer),
   not bundling zink and Turnip.
2. **Hardware video decoding.** The phone's video decoder is reachable: `/dev/video32` and `/dev/video33`
   are Qualcomm's `msm_vidc` V4L2 devices, and the `phablet` user can open them (checked 2026-12-04). The
   likely route is mpv's `v4l2m2m-copy` decoding through FFmpeg. The phone's FFmpeg 6.1 (`libavcodec.so.60`)
   has the `h264_v4l2m2m`, `hevc_v4l2m2m` and `vp9_v4l2m2m` decoders, but no AV1 one (checked
   2026-12-04). Update 2026-12-05: the decoder itself does AV1, and FFmpeg's wrappers fail on this
   driver (no `MMAP`); see [roadmap.md](roadmap.md), phase 3.
3. **Video tests**, each with software and hardware decoding:

   | Stream | Measure |
   | --- | --- |
   | 1080p H.264 (AVC), 30 and 60 fps | dropped frames, CPU load, watts |
   | 1080p and 4K H.265 (HEVC) | the same |
   | AV1, where Bilibili serves it | the same |
   | 30 minutes of playback | battery drop, phone temperature |
   | Live streams, danmaku (the scrolling comments) on | dropped frames |

4. **The 75 fps question.** Whether frames miss refreshes on Lomiri, and whether that shows as stutter in
   video.
5. **The click**: confinement (network, audio, video files, input devices for a controller; or
   unconfined), the desktop file and icon, a smaller bundle (an mpv built with fewer features pulls fewer
   FFmpeg libraries), and the licences (wiliwili is GPL-3.0, plus each bundled library's licence and
   source link).

## Where the work goes

A **fork of wiliwili** ([alpha-liu-01/wiliwili](https://github.com/alpha-liu-01/wiliwili), 2026-12-04),
with the aim of merging the Ubuntu Touch support upstream: wiliwili is not a game and does not need
UTDeck. The build scripts and the notes moved here (2026-12-05); UTDeck keeps a short pointer. Ask wiliwili's author
(xfangfang) early whether an Ubuntu Touch build is welcome upstream, and whether using the name and icon
in the OpenStore is fine. The plan: [roadmap.md](roadmap.md).

## Open questions

- Confined (easier to publish in the OpenStore) or unconfined?
