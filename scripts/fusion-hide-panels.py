#!/usr/bin/env python3
"""Hide Fusion's small override-redirect panels when another app is active.

Fusion's side panels (BROWSER, COMMENTS, ...) are separate override-redirect
windows. The window manager cannot restack them, so they stay on top of other
applications after switching windows. This watcher unmaps such small panels when
Fusion is not the active application and shows them again when Fusion gets focus.
"""
import os
import time

from Xlib import X, display

state = os.environ.get(
    "FUSION_STATE_DIR",
    os.path.join(os.environ.get("XDG_STATE_HOME", os.path.expanduser("~/.local/state")),
                 "fusion360-ubuntu"),
)
os.makedirs(state, exist_ok=True)
LOG = open(os.path.join(state, "panels-fix.log"), "a", buffering=1)

d = display.Display()
root = d.screen().root
ACTIVE = d.intern_atom("_NET_ACTIVE_WINDOW")
hidden = set()


def panels():
    for win in root.query_tree().children:
        try:
            cls = win.get_wm_class()
            attrs = win.get_attributes()
        except Exception:
            continue
        if not cls or not any("fusion360" in c.lower() for c in cls):
            continue
        if not attrs.override_redirect:
            continue
        try:
            width = win.get_geometry().width
        except Exception:
            width = 0
        # Only small side panels; never the main window, sign-in or dialogs.
        if width >= 700:
            continue
        yield win


def fusion_active():
    prop = root.get_full_property(ACTIVE, X.AnyPropertyType)
    if not prop or not prop.value:
        return False
    cur = d.create_resource_object("window", prop.value[0])
    for _ in range(8):
        try:
            cls = cur.get_wm_class()
            if cls and any("fusion360" in c.lower() for c in cls):
                return True
            cur = cur.query_tree().parent
            if cur.id == root.id:
                break
        except Exception:
            break
    return False


while True:
    try:
        active = fusion_active()
        for win in panels():
            try:
                mapped = win.get_attributes().map_state == X.IsViewable
            except Exception:
                continue
            if active:
                if win.id in hidden:
                    try:
                        win.map()
                    except Exception:
                        pass
                    hidden.discard(win.id)
            elif mapped:
                try:
                    win.unmap()
                    LOG.write(f"{time.strftime('%H:%M:%S')} hide panel {win.id:#x}\n")
                except Exception:
                    pass
                hidden.add(win.id)
    except Exception:
        pass
    time.sleep(0.5)
