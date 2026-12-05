# v4l2-decode.py <stream.h264|.hevc|.obu> [dump-frame-index] [capture-fourcc]
# A minimal V4L2 stateful decoder for Qualcomm's msm_vidc, with DMABUF buffers from /dev/dma_heap/system
# (the driver cannot mmap its own MMAP buffers). Feeds an Annex-B stream that has an access unit
# delimiter before each frame, counts the decoded frames, times them, and dumps one frame (raw) to
# /tmp/v4l2dec-frame.<fourcc>.
import fcntl, mmap, os, select, struct, sys, time, ctypes

path = sys.argv[1]
dump_at = int(sys.argv[2]) if len(sys.argv) > 2 else 30
cap_fourcc = sys.argv[3] if len(sys.argv) > 3 else "NV12"
codec = "HEVC" if path.endswith(".hevc") else "AV10" if path.endswith(".obu") else "H264"

def ioc(d, ch, nr, size): return (d << 30) | (size << 16) | (ord(ch) << 8) | nr
G_FMT, S_FMT, REQBUFS = ioc(3, 'V', 4, 208), ioc(3, 'V', 5, 208), ioc(3, 'V', 8, 20)
QBUF, DQBUF = ioc(3, 'V', 15, 88), ioc(3, 'V', 17, 88)
STREAMON, STREAMOFF = ioc(1, 'V', 18, 4), ioc(1, 'V', 19, 4)
G_CTRL, DQEVENT, SUBSCRIBE = ioc(3, 'V', 27, 8), ioc(2, 'V', 89, 136), ioc(1, 'V', 90, 32)
DECODER_CMD = ioc(3, 'V', 96, 72)
HEAP_ALLOC = ioc(3, 'H', 0, 24)
DMABUF_SYNC = ioc(1, 'b', 0, 8)
OUT, CAP, DMABUF = 10, 9, 4
FLAG_LAST = 0x00100000
fcc = lambda s: struct.unpack("<I", s.encode())[0]

# Access units: split at each delimiter NAL (H.264 type 9, HEVC type 35).
data = open(path, "rb").read()
starts, i = [], 0
if codec == "AV10":   # temporal units: walk the OBUs, a new unit at each temporal delimiter (type 2)
    while i < len(data):
        hdr = data[i]; otype = (hdr >> 3) & 0xf; j = i + 1 + ((hdr >> 2) & 1)
        size = shift = 0
        while True:
            byte = data[j]; j += 1; size |= (byte & 0x7f) << shift; shift += 7
            if not byte & 0x80: break
        if otype == 2: starts.append(i)
        i = j + size
    data_ = data; data = b""
while True:
    i = data.find(b"\0\0\1", i)
    if i < 0: break
    nal = data[i + 3]
    if (codec == "H264" and nal & 0x1f == 9) or (codec == "HEVC" and (nal >> 1) & 0x3f == 35):
        starts.append(i - 1 if i > 0 and data[i - 1] == 0 else i)
    i += 3
if codec == "AV10": data = data_
aus = [data[a:b] for a, b in zip(starts, starts[1:] + [len(data)])]
print(f"{os.path.basename(path)}: {codec}, {len(aus)} access units, largest {max(map(len, aus))} bytes")

heap = os.open("/dev/dma_heap/system", os.O_RDONLY | os.O_CLOEXEC)
def dmabuf(size):
    a = bytearray(struct.pack("<QIIQ", size, 0, os.O_RDWR | os.O_CLOEXEC, 0))
    fcntl.ioctl(heap, HEAP_ALLOC, a)
    return struct.unpack_from("<I", a, 8)[0]

fd = os.open("/dev/video32", os.O_RDWR | os.O_NONBLOCK)
def fmt(t, pixfmt=0, w=0, h=0, size=0):
    f = bytearray(208)
    struct.pack_into("<I", f, 0, t)
    struct.pack_into("<III", f, 8, w, h, pixfmt)
    struct.pack_into("<I", f, 28, size)
    struct.pack_into("<B", f, 188, 1)
    return f
def g_fmt(t):
    f = fmt(t); fcntl.ioctl(fd, G_FMT, f)
    w, h, pf = struct.unpack_from("<III", f, 8)
    sizes = struct.unpack_from("<II", f, 28)
    return w, h, struct.pack("<I", pf).decode("latin1"), sizes[0], sizes[1], f[188]
def reqbufs(t, n):
    r = bytearray(struct.pack("<III", n, t, DMABUF) + bytes(8)); fcntl.ioctl(fd, REQBUFS, r)
    return struct.unpack_from("<I", r, 0)[0]
planes = ctypes.create_string_buffer(64)
def qbuf(t, idx, bfd, length, used=0, ts=0):
    ctypes.memset(planes, 0, 64)
    struct.pack_into("<IIi", planes, 0, used, length, bfd)
    b = bytearray(88)
    struct.pack_into("<IIII", b, 0, idx, t, used, 0)
    struct.pack_into("<qq", b, 24, ts, 0)
    struct.pack_into("<I", b, 60, DMABUF)
    struct.pack_into("<Q", b, 64, ctypes.addressof(planes))
    struct.pack_into("<I", b, 72, 1)
    fcntl.ioctl(fd, QBUF, b)
def dqbuf(t):
    ctypes.memset(planes, 0, 64)
    b = bytearray(88)
    struct.pack_into("<II", b, 0, 0, t)
    struct.pack_into("<I", b, 60, DMABUF)
    struct.pack_into("<Q", b, 64, ctypes.addressof(planes))
    struct.pack_into("<I", b, 72, 1)
    try: fcntl.ioctl(fd, DQBUF, b)
    except BlockingIOError: return None
    idx, _, _, flags = struct.unpack_from("<IIII", b, 0)
    return idx, flags, struct.unpack_from("<I", planes, 0)[0], struct.unpack_from("<q", b, 24)[0]
def streamon(t): fcntl.ioctl(fd, STREAMON, struct.pack("<I", t))

for ev in (5, 2):  # SOURCE_CHANGE, EOS
    fcntl.ioctl(fd, SUBSCRIBE, struct.pack("<III", ev, 0, 0) + bytes(20))
W, H = (3840, 2160) if "2160p" in path else (1920, 1080)   # as a player knows it from the container
fcntl.ioctl(fd, S_FMT, fmt(OUT, fcc(codec), W, H, 4 << 20))
ow, oh, opf, osize, _, _ = g_fmt(OUT)
n_out = reqbufs(OUT, 8)
out_bufs = []
for _ in range(n_out):
    bfd = dmabuf(osize)
    out_bufs.append((bfd, mmap.mmap(bfd, osize)))
print(f"OUTPUT: {opf}, buffers {n_out} x {osize} bytes (DMABUF, system heap)")
streamon(OUT)

free_out, next_au, cap_bufs, frames, done = list(range(n_out)), 0, [], 0, False
first_frame_t = t0 = time.time(); c0 = os.times(); stopped = False
poll = select.poll(); poll.register(fd, select.POLLIN | select.POLLOUT | select.POLLPRI)
while not done:
    while free_out and next_au < len(aus):
        i = free_out.pop(); bfd, mm = out_bufs[i]; au = aus[next_au]
        fcntl.ioctl(bfd, DMABUF_SYNC, struct.pack("<Q", 0 | 2))   # START | WRITE
        mm.seek(0); mm.write(au)
        fcntl.ioctl(bfd, DMABUF_SYNC, struct.pack("<Q", 4 | 2))   # END | WRITE
        qbuf(OUT, i, bfd, osize, len(au), next_au); next_au += 1
    if next_au == len(aus) and not stopped:
        fcntl.ioctl(fd, DECODER_CMD, bytearray(struct.pack("<II", 1, 0) + bytes(64))); stopped = True
    if not poll.poll(5000):
        print("timeout: no progress for 5 s"); break
    while (r := dqbuf(OUT)) is not None:
        free_out.append(r[0])
    try:
        e = bytearray(136); fcntl.ioctl(fd, DQEVENT, e)
        etype = struct.unpack_from("<I", e, 0)[0]
        if etype == 5:
            w, h, pf, size, bpl, np_ = g_fmt(CAP)
            print(f"source change: {w}x{h}, decoder offers {pf}, {np_} plane(s)")
            fcntl.ioctl(fd, S_FMT, fmt(CAP, fcc(cap_fourcc), w, h))
            w, h, pf, size, bpl, np_ = g_fmt(CAP)
            c = bytearray(struct.pack("<Ii", 0x00980927, 0)); fcntl.ioctl(fd, G_CTRL, c)
            need = struct.unpack_from("<i", c, 4)[0]
            n_cap = reqbufs(CAP, need + 2)
            print(f"CAPTURE: {pf} {w}x{h}, stride {bpl}, {size} bytes, min {need}, buffers {n_cap} (DMABUF)")
            cap_bufs = [(dmabuf(size), size) for _ in range(n_cap)]
            for i, (bfd, size) in enumerate(cap_bufs): qbuf(CAP, i, bfd, size)
            streamon(CAP); cap_w, cap_h, cap_pf, cap_bpl = w, h, pf, bpl
            first_frame_t = time.time()
        elif etype == 2:
            print("EOS event")
    except OSError:
        pass
    while cap_bufs and (r := dqbuf(CAP)) is not None:
        idx, flags, used, ts = r
        if used:
            frames += 1
            if frames == dump_at:
                bfd, size = cap_bufs[idx]
                fcntl.ioctl(bfd, DMABUF_SYNC, struct.pack("<Q", 0 | 1))
                mm = mmap.mmap(bfd, size, prot=mmap.PROT_READ)
                t = time.time(); raw = mm[:used]; copy_ms = (time.time() - t) * 1000
                fcntl.ioctl(bfd, DMABUF_SYNC, struct.pack("<Q", 4 | 1)); mm.close()
                open(f"/tmp/v4l2dec-frame.{cap_pf}", "wb").write(raw)
                print(f"frame {frames} (pts {ts}): {used} bytes dumped, read back in {copy_ms:.1f} ms")
        if flags & FLAG_LAST:
            done = True; break
        bfd, size = cap_bufs[idx]; qbuf(CAP, idx, bfd, size)
t1 = time.time(); c1 = os.times()
cpu = (c1.user - c0.user) + (c1.system - c0.system)
print(f"RESULT {os.path.basename(path)}: {frames} frames decoded of {len(aus)}, "
      f"{frames / (t1 - first_frame_t):.0f} fps after the size was known, CPU {cpu:.2f} s over {t1 - t0:.1f} s")
fcntl.ioctl(fd, STREAMOFF, struct.pack("<I", CAP)); fcntl.ioctl(fd, STREAMOFF, struct.pack("<I", OUT))
