# Probes for the phone's video decoder and EGL

Small Python programs, run on the phone (they need only the `phablet` user), behind the findings in
[docs/ut-click/roadmap.md](../../../docs/ut-click/roadmap.md), phase 3. Copy one over with `adb push`
and run it with `python3`.

| Program | What it shows |
| --- | --- |
| `v4l2-probe.py /dev/video32` | a V4L2 decoder's formats, the buffer kinds it supports, whether its `MMAP` buffers map |
| `v4l2-decode.py <stream> [frame] [fourcc]` | a minimal stateful decoder with `DMABUF` buffers from `/dev/dma_heap/system`: decodes an Annex-B H.264/H.265 stream (with access unit delimiters) or an AV1 OBU stream (`.obu`), times it, dumps one frame to `/tmp/v4l2dec-frame.<fourcc>` |
| `mpv-decode.py <file> <hwdec> [frames]` | decodes a file as fast as possible through the bundled libmpv (no output) and reports the decoder used, speed and CPU time; needs `LD_LIBRARY_PATH` set to the build's `lib/` |
| `gralloc-alloc.py` | allocates gralloc buffers through libhybris (RGBA, NV12, Qualcomm's video NV12) and prints their handles (dma-buf descriptors, sizes, ints) |
| `zerocopy.py <stream.h264> [frame]` | the zero-copy chain without mpv: gralloc NV12 buffers as the decoder's capture buffers, one decoded buffer as an EGLImage (`eglHybrisCreateRemoteBuffer`, `EGL_NATIVE_BUFFER_ANDROID`), sampled by the GPU as an external texture into RGB, read back to `/tmp/zerocopy.rgba` (needs `XDG_RUNTIME_DIR` and `WAYLAND_DISPLAY`) |
| `mpv-render.py <file> <hwdec> [seconds]` | plays a file through the bundled libmpv's render API into a GLES pbuffer, as wiliwili does, and reports the decoder used, frames rendered, CPU and drops, with one frame saved to `/tmp/mpv-render.rgba` (1280x720, bottom-up); compares `v4l2m2m-copy` with `drm` (zero copy) |
| `egl-extensions.py` | the EGL extensions of the Wayland session's display (needs `XDG_RUNTIME_DIR` and `WAYLAND_DISPLAY`) |

Test streams: FFmpeg's `testsrc2`, e.g.
`ffmpeg -f lavfi -i testsrc2=size=1920x1080:rate=60 -t 10 -pix_fmt yuv420p -c:v libx264 -x264-params aud=1 -f h264 h264-1080p60.h264`
(`libx265 -x265-params aud=1 -f hevc` for H.265, `libsvtav1 -f obu` for AV1).
