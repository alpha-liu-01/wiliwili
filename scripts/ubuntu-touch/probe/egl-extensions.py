# Lists the phone's EGL extensions (libhybris on the Adreno driver), on the Wayland session's display.
import ctypes
egl = ctypes.CDLL("libEGL.so.1"); wl = ctypes.CDLL("libwayland-client.so.0")
wl.wl_display_connect.restype = ctypes.c_void_p; wl.wl_display_connect.argtypes = [ctypes.c_char_p]
egl.eglGetDisplay.restype = ctypes.c_void_p; egl.eglGetDisplay.argtypes = [ctypes.c_void_p]
egl.eglInitialize.argtypes = [ctypes.c_void_p, ctypes.c_void_p, ctypes.c_void_p]
egl.eglQueryString.restype = ctypes.c_char_p; egl.eglQueryString.argtypes = [ctypes.c_void_p, ctypes.c_int]
print("client:", (egl.eglQueryString(None, 0x3055) or b"").decode())
d = egl.eglGetDisplay(wl.wl_display_connect(None))
print("init:", egl.eglInitialize(d, None, None))
print("vendor:", egl.eglQueryString(d, 0x3053).decode(), "|", egl.eglQueryString(d, 0x3054).decode())
for e in sorted(egl.eglQueryString(d, 0x3055).decode().split()): print(" ", e)
