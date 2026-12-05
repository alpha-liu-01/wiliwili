# gralloc-alloc.py: allocates Android gralloc buffers through libhybris' libgralloc (RGBA, NV12 and Qualcomm's
# video NV12) and prints their handles: file descriptors (dma-bufs) with sizes, and the handle's ints.
import ctypes, os
g = ctypes.CDLL("libgralloc.so.1")
g.hybris_gralloc_initialize.argtypes = [ctypes.c_int]
g.hybris_gralloc_allocate.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_int, ctypes.c_int,
                                      ctypes.POINTER(ctypes.c_void_p), ctypes.POINTER(ctypes.c_uint32)]
print("initialize:", g.hybris_gralloc_initialize(0))
class NativeHandle(ctypes.Structure):   # native_handle_t: version, numFds, numInts, data[]
    _fields_ = [("version", ctypes.c_int), ("numFds", ctypes.c_int), ("numInts", ctypes.c_int)]
for name, fmt, usage in [("RGBA_8888, texture", 1, 0x100), ("RGBA_8888, texture+render", 1, 0x300),
                         ("RGBA_8888, sw read/write+texture", 1, 0x133),
                         ("NV12 0x23, texture+video decoder", 0x23, 0x100 | 0x400000),
                         ("QC VENUS NV12, texture+video decoder", 0x7FA30C04, 0x100 | 0x400000),
                         ("QC VENUS NV12, texture", 0x7FA30C04, 0x100)]:
    h, stride = ctypes.c_void_p(0), ctypes.c_uint32(0)
    r = g.hybris_gralloc_allocate(1920, 1080, fmt, usage, ctypes.byref(h), ctypes.byref(stride))
    line = f"{name:40s} -> {r} stride {stride.value}"
    if r == 0 and h.value:
        nh = NativeHandle.from_address(h.value)
        data = (ctypes.c_int * (nh.numFds + nh.numInts)).from_address(h.value + 12)
        fds = list(data[:nh.numFds]); ints = [hex(x & 0xffffffff) for x in data[nh.numFds:nh.numFds + nh.numInts]]
        line += f" fds {fds} sizes {[os.lseek(f, 0, os.SEEK_END) for f in fds]} ints({nh.numInts}) {ints[:16]}"
    print(line)
