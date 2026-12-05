# maliit-client.py [seconds]: asks Lomiri's on-screen keyboard (maliit) to show, as a Qt app's input
# context does, and prints what the keyboard sends back (committed text, preedit, keys), for the time
# given (default 30 s). Uses maliit's peer-to-peer D-Bus protocol (maliit-framework's
# minputmethodserver1interface.xml / minputmethodcontext1interface.xml). Needs
# DBUS_SESSION_BUS_ADDRESS. Runs without a window of its own: whether the keyboard needs one is
# part of what this shows.
import sys
import dbus, dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

DBusGMainLoop(set_as_default=True)
seconds = float(sys.argv[1]) if len(sys.argv) > 1 else 30

address = dbus.SessionBus().get_object("org.maliit.server", "/org/maliit/server/address").Get(
    "org.maliit.Server.Address", "address", dbus_interface="org.freedesktop.DBus.Properties")
print("maliit server:", address, flush=True)
conn = dbus.connection.Connection(address)

CTX = "com.meego.inputmethod.inputcontext1"

class InputContext(dbus.service.Object):
    @dbus.service.method(CTX, in_signature="", out_signature="")
    def activationLostEvent(self): print("activationLostEvent", flush=True)
    @dbus.service.method(CTX, in_signature="", out_signature="")
    def imInitiatedHide(self): print("imInitiatedHide", flush=True)
    @dbus.service.method(CTX, in_signature="siii", out_signature="")
    def commitString(self, s, start, length, cursor): print(f"commitString {s!r} ({start}, {length}, {cursor})", flush=True)
    @dbus.service.method(CTX, in_signature="sa(iii)iii", out_signature="")
    def updatePreedit(self, s, fmt, start, length, cursor): print(f"updatePreedit {s!r}", flush=True)
    @dbus.service.method(CTX, in_signature="iiisbiy", out_signature="")
    def keyEvent(self, typ, key, mods, text, auto, count, req): print(f"keyEvent type {typ} key {key:#x} text {text!r} request {req}", flush=True)
    @dbus.service.method(CTX, in_signature="iiii", out_signature="")
    def updateInputMethodArea(self, x, y, w, h): print(f"updateInputMethodArea {x},{y} {w}x{h}", flush=True)
    @dbus.service.method(CTX, in_signature="b", out_signature="")
    def setGlobalCorrectionEnabled(self, b): pass
    @dbus.service.method(CTX, in_signature="", out_signature="biiii")
    def preeditRectangle(self): return (False, 0, 0, 0, 0)
    @dbus.service.method(CTX, in_signature="b", out_signature="")
    def setRedirectKeys(self, b): pass
    @dbus.service.method(CTX, in_signature="b", out_signature="")
    def setDetectableAutoRepeat(self, b): pass
    @dbus.service.method(CTX, in_signature="ii", out_signature="")
    def setSelection(self, a, b): pass
    @dbus.service.method(CTX, in_signature="", out_signature="bs")
    def selection(self): return (False, "")
    @dbus.service.method(CTX, in_signature="s", out_signature="")
    def setLanguage(self, s): print(f"setLanguage {s!r}", flush=True)
    @dbus.service.method(CTX, in_signature="isssv", out_signature="")
    def notifyExtendedAttributeChanged(self, i, a, b, c, v): pass
    @dbus.service.method(CTX, in_signature="a(sssia(ssibva{sv}))", out_signature="")
    def pluginSettingsLoaded(self, s): pass

ctx = InputContext(conn, "/com/meego/inputmethod/inputcontext")
server = dbus.Interface(conn.get_object(None, "/com/meego/inputmethod/uiserver1"), "com.meego.inputmethod.uiserver1")
server.activateContext()
state = dbus.Dictionary({
    "focusState": dbus.Boolean(True, variant_level=1),
    "contentType": dbus.Int32(0, variant_level=1),           # free text
    "correctionEnabled": dbus.Boolean(False, variant_level=1),
    "predictionEnabled": dbus.Boolean(True, variant_level=1),
    "autocapitalizationEnabled": dbus.Boolean(False, variant_level=1),
    "surroundingText": dbus.String("", variant_level=1),
    "cursorPosition": dbus.Int32(0, variant_level=1),
    "anchorPosition": dbus.Int32(0, variant_level=1),
    "hiddenText": dbus.Boolean(False, variant_level=1),
}, signature="sv")
server.updateWidgetInformation(state, True)
server.showInputMethod()
print(f"asked to show the keyboard; listening for {seconds:.0f} s", flush=True)

def done():
    state["focusState"] = dbus.Boolean(False, variant_level=1)
    server.updateWidgetInformation(state, True)
    server.hideInputMethod()
    print("hidden", flush=True)
    loop.quit()
loop = GLib.MainLoop()
GLib.timeout_add(int(seconds * 1000), done)
loop.run()
