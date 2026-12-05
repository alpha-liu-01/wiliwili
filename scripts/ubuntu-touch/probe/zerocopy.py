# zerocopy.py <stream.h264> [frame]: the zero-copy chain without mpv.
# 1. NV12 video buffers from Android's gralloc (libhybris' libgralloc), 2. the V4L2 decoder writes into
# their dma-bufs (DMABUF capture buffers), 3. one decoded buffer becomes an EGLImage
# (eglHybrisCreateRemoteBuffer + EGL_NATIVE_BUFFER_ANDROID), 4. the GPU samples it as an external
# (YUV) texture into an RGB framebuffer; the pixels are read back to /tmp/zerocopy.rgba.
import ctypes, fcntl, mmap, os, select, struct, sys, time

path = sys.argv[1]
want = int(sys.argv[2]) if len(sys.argv) > 2 else 30
W, H = 1920, 1080

# --- 1. gralloc buffers --------------------------------------------------------------------------
g = ctypes.CDLL("libgralloc.so.1")
g.hybris_gralloc_initialize.argtypes = [ctypes.c_int]
g.hybris_gralloc_allocate.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                                      ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_uint32)]
g.hybris_gralloc_initialize(0)
FMT, USAGE = 0x7FA30C04, 0x100 | 0x400000          # Qualcomm NV12 (VENUS); texture + video decoder
class Gbuf:
    def __init__(self):
        h, stride = ctypes.c_void_p(0), ctypes.c_uint32(0)
        assert g.hybris_gralloc_allocate(W, H, FMT, USAGE, ctypes.byref(h), ctypes.byref(stride)) == 0
        self.handle, self.stride = h.value, stride.value
        nfds, nints = struct.unpack_from("<ii", ctypes.string_at(h.value + 4, 8))
        data = (ctypes.c_int * (nfds + nints)).from_address(h.value + 12)
        self.fds, self.ints = list(data[:nfds]), list(data[nfds:nfds + nints])
        self.size = os.lseek(self.fds[0], 0, os.SEEK_END)

# --- 2. V4L2 decoding into them -------------------------------------------------------------------
def ioc(d, ch, nr, size): return (d << 30) | (size << 16) | (ord(ch) << 8) | nr
G_FMT, S_FMT, REQBUFS = ioc(3, 'V', 4, 208), ioc(3, 'V', 5, 208), ioc(3, 'V', 8, 20)
QBUF, DQBUF = ioc(3, 'V', 15, 88), ioc(3, 'V', 17, 88)
STREAMON, STREAMOFF = ioc(1, 'V', 18, 4), ioc(1, 'V', 19, 4)
DQEVENT, SUBSCRIBE, DECODER_CMD = ioc(2, 'V', 89, 136), ioc(1, 'V', 90, 32), ioc(3, 'V', 96, 72)
HEAP_ALLOC, DMABUF_SYNC = ioc(3, 'H', 0, 24), ioc(1, 'b', 0, 8)
OUT, CAP, DMABUF, FLAG_LAST = 10, 9, 4, 0x00100000
fcc = lambda s: struct.unpack("<I", s.encode())[0]
data = open(path, "rb").read()
starts, i = [], 0
while (i := data.find(b"\0\0\1", i)) >= 0:
    if data[i + 3] & 0x1f == 9: starts.append(i - 1 if i and data[i - 1] == 0 else i)
    i += 3
aus = [data[a:b] for a, b in zip(starts, starts[1:] + [len(data)])]
heap = os.open("/dev/dma_heap/system", os.O_RDONLY)
def heapbuf(size):
    a = bytearray(struct.pack("<QIIQ", size, 0, os.O_RDWR, 0)); fcntl.ioctl(heap, HEAP_ALLOC, a)
    return struct.unpack_from("<I", a, 8)[0]
fd = os.open("/dev/video32", os.O_RDWR | os.O_NONBLOCK)
def fmt(t, pf=0, w=0, h=0, size=0):
    f = bytearray(208); struct.pack_into("<I", f, 0, t); struct.pack_into("<III", f, 8, w, h, pf)
    struct.pack_into("<I", f, 28, size); struct.pack_into("<B", f, 188, 1); return f
def g_fmt(t):
    f = fmt(t); fcntl.ioctl(fd, G_FMT, f)
    return struct.unpack_from("<III", f, 8) + struct.unpack_from("<II", f, 28)
def reqbufs(t, n):
    r = bytearray(struct.pack("<III", n, t, DMABUF) + bytes(8)); fcntl.ioctl(fd, REQBUFS, r)
    return struct.unpack_from("<I", r, 0)[0]
planes = ctypes.create_string_buffer(64)
def qbuf(t, idx, bfd, length, used=0, ts=0):
    ctypes.memset(planes, 0, 64); struct.pack_into("<IIi", planes, 0, used, length, bfd)
    b = bytearray(88); struct.pack_into("<IIII", b, 0, idx, t, used, 0); struct.pack_into("<qq", b, 24, ts, 0)
    struct.pack_into("<I", b, 60, DMABUF); struct.pack_into("<Q", b, 64, ctypes.addressof(planes))
    struct.pack_into("<I", b, 72, 1); fcntl.ioctl(fd, QBUF, b)
def dqbuf(t):
    ctypes.memset(planes, 0, 64); b = bytearray(88); struct.pack_into("<II", b, 0, 0, t)
    struct.pack_into("<I", b, 60, DMABUF); struct.pack_into("<Q", b, 64, ctypes.addressof(planes))
    struct.pack_into("<I", b, 72, 1)
    try: fcntl.ioctl(fd, DQBUF, b)
    except BlockingIOError: return None
    idx, _, _, flags = struct.unpack_from("<IIII", b, 0)
    return idx, flags, struct.unpack_from("<I", planes, 0)[0]
for ev in (5, 2): fcntl.ioctl(fd, SUBSCRIBE, struct.pack("<III", ev, 0, 0) + bytes(20))
fcntl.ioctl(fd, S_FMT, fmt(OUT, fcc("H264"), W, H, 4 << 20))
osize = g_fmt(OUT)[3]
n_out = reqbufs(OUT, 8)
out = []
for _ in range(n_out):
    b = heapbuf(osize); out.append((b, mmap.mmap(b, osize)))
fcntl.ioctl(fd, STREAMON, struct.pack("<I", OUT))
free_out, nxt, cap, frames, picked, stopped = list(range(n_out)), 0, [], 0, None, False
poll = select.poll(); poll.register(fd, select.POLLIN | select.POLLOUT | select.POLLPRI)
t0 = time.time()
while picked is None:
    while free_out and nxt < len(aus):
        i = free_out.pop(); b, mm = out[i]; mm.seek(0); mm.write(aus[nxt])
        qbuf(OUT, i, b, osize, len(aus[nxt]), nxt); nxt += 1
    if not poll.poll(5000): sys.exit(f"stalled: {frames} frames")
    while (r := dqbuf(OUT)) is not None: free_out.append(r[0])
    try:
        e = bytearray(136); fcntl.ioctl(fd, DQEVENT, e)
        if struct.unpack_from("<I", e, 0)[0] == 5:
            w, h, pf, size, bpl = g_fmt(CAP)
            fcntl.ioctl(fd, S_FMT, fmt(CAP, fcc("NV12"), w, h))
            w, h, pf, size, bpl = g_fmt(CAP)
            n = reqbufs(CAP, 12)
            cap = [Gbuf() for _ in range(n)]
            print(f"decoder: NV12 {w}x{h}, stride {bpl}, {size} bytes; gralloc buffers: {cap[0].size} bytes, "
                  f"stride {cap[0].stride}, {len(cap[0].fds)} fds")
            for k, gb in enumerate(cap): qbuf(CAP, k, gb.fds[0], gb.size)
            fcntl.ioctl(fd, STREAMON, struct.pack("<I", CAP))
    except OSError: pass
    while cap and (r := dqbuf(CAP)) is not None:
        idx, flags, used = r
        if used: frames += 1
        if frames == want and used:
            picked = cap[idx]; break
        qbuf(CAP, idx, cap[idx].fds[0], cap[idx].size)
print(f"frame {frames} decoded into a gralloc buffer ({time.time() - t0:.2f} s)")

# --- 3. EGLImage from the gralloc buffer, 4. sampled by the GPU -------------------------------------
egl = ctypes.CDLL("libEGL.so.1"); gl = ctypes.CDLL("libGLESv2.so.2")
P, I, U = ctypes.c_void_p, ctypes.c_int, ctypes.c_uint
egl.eglGetDisplay.restype = P; egl.eglGetDisplay.argtypes = [P]
egl.eglInitialize.argtypes = [P, P, P]
egl.eglChooseConfig.argtypes = [P, P, P, I, ctypes.POINTER(I)]
egl.eglCreatePbufferSurface.restype = P; egl.eglCreatePbufferSurface.argtypes = [P, P, P]
egl.eglCreateContext.restype = P; egl.eglCreateContext.argtypes = [P, P, P, P]
egl.eglMakeCurrent.argtypes = [P, P, P, P]
egl.eglGetProcAddress.restype = P; egl.eglGetProcAddress.argtypes = [ctypes.c_char_p]
egl.eglGetError.restype = I
egl.eglBindAPI(0x30A0)                                      # EGL_OPENGL_ES_API
wl = ctypes.CDLL("libwayland-client.so.0"); wl.wl_display_connect.restype = P; wl.wl_display_connect.argtypes = [ctypes.c_char_p]
dpy = egl.eglGetDisplay(wl.wl_display_connect(None)); print("eglInitialize", egl.eglInitialize(dpy, None, None))
cfg_attr = (I * 13)(0x3033, 0x0001, 0x3040, 0x0004, 0x3024, 8, 0x3023, 8, 0x3022, 8, 0x3021, 8, 0x3038)
cfg, n = P(), I()
egl.eglChooseConfig(dpy, cfg_attr, ctypes.byref(cfg), 1, ctypes.byref(n)); print("configs", n.value)
surf = egl.eglCreatePbufferSurface(dpy, cfg, (I * 5)(0x3057, W, 0x3056, H, 0x3038))
ctx = egl.eglCreateContext(dpy, cfg, None, (I * 3)(0x3098, 2, 0x3038))
print("pbuffer", bool(surf), "context", bool(ctx), "current", egl.eglMakeCurrent(dpy, surf, surf, ctx))
remote = ctypes.CFUNCTYPE(U, I, I, I, I, I, I, ctypes.POINTER(I), I, ctypes.POINTER(I), ctypes.POINTER(P))(
    egl.eglGetProcAddress(b"eglHybrisCreateRemoteBuffer"))
cb = P()
ints = (I * len(picked.ints))(*picked.ints); fds = (I * len(picked.fds))(*picked.fds)
ok = remote(W, H, USAGE, FMT, picked.stride, len(picked.ints), ints, len(picked.fds), fds, ctypes.byref(cb))
print("eglHybrisCreateRemoteBuffer", ok, "error", hex(egl.eglGetError()))
create_image = ctypes.CFUNCTYPE(P, P, P, U, P, P)(egl.eglGetProcAddress(b"eglCreateImageKHR"))
img = create_image(dpy, None, 0x3140, cb, (I * 3)(0x30D2, 1, 0x3038))   # EGL_NATIVE_BUFFER_ANDROID, preserved
print("eglCreateImageKHR", bool(img), "error", hex(egl.eglGetError()))
target_tex = ctypes.CFUNCTYPE(None, U, P)(egl.eglGetProcAddress(b"glEGLImageTargetTexture2DOES"))
EXT = 0x8D65                                                # GL_TEXTURE_EXTERNAL_OES
tex = U(); gl.glGenTextures(1, ctypes.byref(tex)); gl.glBindTexture(EXT, tex)
gl.glTexParameteri(EXT, 0x2801, 0x2601); gl.glTexParameteri(EXT, 0x2800, 0x2601)
target_tex(EXT, img); print("glEGLImageTargetTexture2DOES error", hex(gl.glGetError()))
def shader(kind, src):
    s = gl.glCreateShader(kind); b = ctypes.c_char_p(src.encode())
    gl.glShaderSource(s, 1, ctypes.byref(b), None); gl.glCompileShader(s)
    ok = I(); gl.glGetShaderiv(s, 0x8B81, ctypes.byref(ok))
    if not ok.value:
        log = ctypes.create_string_buffer(2048); gl.glGetShaderInfoLog(s, 2048, None, log); print(log.value.decode())
    return s
prog = gl.glCreateProgram()
gl.glAttachShader(prog, shader(0x8B31, "attribute vec2 p; varying vec2 uv; void main(){ uv = vec2(p.x*0.5+0.5, 0.5-p.y*0.5); gl_Position = vec4(p,0.0,1.0); }"))
gl.glAttachShader(prog, shader(0x8B30, "#extension GL_OES_EGL_image_external : require\nprecision mediump float; varying vec2 uv; uniform samplerExternalOES t; void main(){ gl_FragColor = texture2D(t, uv); }"))
gl.glBindAttribLocation(prog, 0, b"p"); gl.glLinkProgram(prog); gl.glUseProgram(prog)
quad = (ctypes.c_float * 8)(-1, -1, 1, -1, -1, 1, 1, 1)
gl.glViewport(0, 0, W, H); gl.glVertexAttribPointer(0, 2, 0x1406, 0, 0, quad); gl.glEnableVertexAttribArray(0)
gl.glDrawArrays(5, 0, 4)                                    # GL_TRIANGLE_STRIP
px = ctypes.create_string_buffer(W * H * 4)
gl.glReadPixels(0, 0, W, H, 0x1908, 0x1401, px)             # GL_RGBA, GL_UNSIGNED_BYTE
print("draw + glReadPixels error", hex(gl.glGetError()))
open("/tmp/zerocopy.rgba", "wb").write(px.raw)
print("read back to /tmp/zerocopy.rgba")
