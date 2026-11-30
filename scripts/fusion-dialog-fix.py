#!/usr/bin/env python3
"""Fusion 360 under Wine: keep modal dialogs usable.

Fusion creates full-screen override-redirect "Fusion360" curtains that dim its
dialogs, and it often leaves real dialogs (Open/Save/...) underneath the main
window. Mouse clicks then land on the covering window, while the keyboard still
works.

This watcher:
  * unmaps full-screen override curtains;
  * while Fusion is the active application, keeps real dialogs raised above the
    main window and focuses newly created dialogs.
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
LOG = open(os.path.join(state, "dialog-fix.log"), "a", buffering=1)

d = display.Display()
root = d.screen().root
ACTIVE = d.intern_atom("_NET_ACTIVE_WINDOW")
seen = set()


def fusion_class(win):
    try:
        cls = win.get_wm_class()
        return bool(cls) and any("fusion360" in c.lower() for c in cls)
    except Exception:
        return False


def name(win):
    try:
        return win.get_wm_name() or ""
    except Exception:
        return ""


def geom(win):
    try:
        g = win.get_geometry()
        return g.width, g.height
    except Exception:
        return 0, 0


def curtain(win):
    """Full-size, non-interactive overlay that dims dialogs."""
    if not fusion_class(win):
        return False
    try:
        attrs = win.get_attributes()
        if not attrs.override_redirect or attrs.map_state != X.IsViewable:
            return False
        if name(win) != "Fusion360":
            return False
        w, h = geom(win)
        if w < 1000 or h < 700:
            return False
        hints = win.get_wm_hints()
        return not (hints is not None and getattr(hints, "input", False))
    except Exception:
        return False


def main_window(windows):
    best = None
    for win in windows:
        if not fusion_class(win):
            continue
        w, _ = geom(win)
        if w >= 1000 and ("Autodesk Fusion" in name(win) or name(win).startswith("Untitled")):
            best = win
    return best


def dialog(win):
    if not fusion_class(win):
        return False
    try:
        attrs = win.get_attributes()
        if attrs.override_redirect or attrs.map_state != X.IsViewable:
            return False
    except Exception:
        return False
    title = name(win)
    if not title or "Autodesk Fusion" in title or "Signing in" in title or title == "Fusion360":
        return False
    w, h = geom(win)
    return w >= 400 and h >= 200


def is_fusion_window(win):
    cur = win
    for _ in range(8):
        try:
            if fusion_class(cur):
                return True
            cur = cur.query_tree().parent
            if cur.id == root.id:
                break
        except Exception:
            break
    return False


def fusion_active():
    prop = root.get_full_property(ACTIVE, X.AnyPropertyType)
    if not prop or not prop.value:
        return False
    return is_fusion_window(d.create_resource_object("window", prop.value[0]))


while True:
    try:
        windows = list(root.query_tree().children)
        main = main_window(windows)
        active = fusion_active()

        for win in windows:
            if curtain(win):
                try:
                    win.unmap()
                    LOG.write(f"{time.strftime('%H:%M:%S')} unmap curtain {win.id:#x}\n")
                except Exception:
                    pass

        for win in windows:
            if not dialog(win):
                continue
            wid = win.id
            new = wid not in seen
            if new:
                seen.add(wid)
            if active:
                try:
                    if main is not None:
                        main.configure(stack_mode=X.Above)
                    win.configure(stack_mode=X.Above)
                    if new:
                        d.set_input_focus(win, X.RevertToParent, X.CurrentTime)
                        LOG.write(f"{time.strftime('%H:%M:%S')} raised dialog {wid:#x} {name(win)!r}\n")
                except Exception as exc:
                    if new:
                        LOG.write(f"{time.strftime('%H:%M:%S')} raise failed {wid:#x}: {exc}\n")

        seen &= {win.id for win in windows}
    except Exception:
        pass
    time.sleep(0.3)
