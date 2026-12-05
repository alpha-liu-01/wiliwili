# v4l2-probe.py <device>: what a V4L2 memory-to-memory decoder offers, and whether MMAP buffers work.
import fcntl, mmap, os, struct, sys
dev = sys.argv[1]
fd = os.open(dev, os.O_RDWR)
def ioc(dirn, nr, size): return (dirn << 30) | (size << 16) | (ord('V') << 8) | nr
QUERYCAP, ENUM_FMT, S_FMT, REQBUFS, QUERYBUF = ioc(2, 0, 104), ioc(3, 2, 64), ioc(3, 5, 208), ioc(3, 8, 20), ioc(3, 9, 88)
OUT, CAP = 10, 9          # V4L2_BUF_TYPE_VIDEO_{OUTPUT,CAPTURE}_MPLANE
fourcc = lambda v: struct.pack("<I", v).decode("latin1")
b = bytearray(104); fcntl.ioctl(fd, QUERYCAP, b)
drv, card = b[0:16].split(b"\0")[0].decode(), b[16:48].split(b"\0")[0].decode()
caps, dcaps = struct.unpack_from("<II", b, 84)
print(f"{dev}: driver {drv}, card {card}, device caps {dcaps:#x}")
for t, name in ((OUT, "takes (OUTPUT)"), (CAP, "gives (CAPTURE)")):
    fmts, i = [], 0
    while True:
        d = bytearray(64); struct.pack_into("<II", d, 0, i, t)
        try: fcntl.ioctl(fd, ENUM_FMT, d)
        except OSError: break
        fmts.append(fourcc(struct.unpack_from("<I", d, 44)[0])); i += 1
    print(f"  {name}: {' '.join(fmts) or '-'}")
def reqbufs(t, mem, count):
    r = bytearray(20); struct.pack_into("<III", r, 0, count, t, mem)
    fcntl.ioctl(fd, REQBUFS, r); return struct.unpack_from("<II", r, 0)[0], struct.unpack_from("<I", r, 12)[0]
f = bytearray(208); struct.pack_into("<I", f, 0, OUT); struct.pack_into("<III", f, 8, 1920, 1080, 0x34363248)  # 'H264'; the union starts at 8
try: fcntl.ioctl(fd, S_FMT, f); print(f"  S_FMT OUTPUT H264 1920x1080: ok, sizeimage {struct.unpack_from('<I', f, 28)[0]}")
except OSError as e: print(f"  S_FMT OUTPUT H264: {e}")
for t, name in ((OUT, "OUTPUT"), (CAP, "CAPTURE")):
    try:
        _, c = reqbufs(t, 1, 0)
        kinds = [k for bit, k in ((1, "MMAP"), (2, "USERPTR"), (4, "DMABUF")) if c & bit]
        print(f"  {name} buffer kinds (REQBUFS caps {c:#x}): {' '.join(kinds)}")
    except OSError as e: print(f"  {name} REQBUFS count=0: {e}")
try:
    n, _ = reqbufs(OUT, 1, 2); print(f"  OUTPUT REQBUFS MMAP x2: got {n}")
    planes = bytearray(64 * 8)
    pb = (ctypes := __import__("ctypes")).create_string_buffer(bytes(planes), len(planes))
    q = bytearray(88); struct.pack_into("<II", q, 0, 0, OUT); struct.pack_into("<I", q, 60, 1)
    struct.pack_into("<Q", q, 64, ctypes.addressof(pb)); struct.pack_into("<I", q, 72, 8)
    fcntl.ioctl(fd, QUERYBUF, q)
    length, off = struct.unpack_from("<I", pb.raw, 4)[0], struct.unpack_from("<I", pb.raw, 8)[0]
    print(f"  QUERYBUF 0: plane length {length}, offset {off:#x}")
    try: mm = mmap.mmap(fd, length, mmap.MAP_SHARED, mmap.PROT_READ | mmap.PROT_WRITE, offset=off); print("  mmap: ok"); mm.close()
    except OSError as e: print(f"  mmap: {e}")
except OSError as e: print(f"  MMAP buffers: {e}")
os.close(fd)
