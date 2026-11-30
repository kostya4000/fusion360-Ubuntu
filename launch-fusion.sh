#!/bin/bash
# Launch Autodesk Fusion 360 under Wine with the fixes from this repository.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/fusion360-ubuntu/config.sh"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/fusion360-ubuntu"
mkdir -p "$STATE"
LOG="$STATE/launch.log"

if [ ! -f "$CONFIG" ]; then
    echo "Fusion 360 is not configured yet. Run: $SCRIPT_DIR/install.sh" >&2
    exit 1
fi
# shellcheck disable=SC1090
. "$CONFIG"

: "${FUSION_WINE:?FUSION_WINE is not set - re-run install.sh}"
: "${FUSION_PREFIX:?FUSION_PREFIX is not set - re-run install.sh}"

export WINEPREFIX="$FUSION_PREFIX"
export FUSION_STATE_DIR="$STATE"

# Browser bridge for the Autodesk sign-in flow.
export PATH="$SCRIPT_DIR/scripts:$PATH"
export BROWSER="$SCRIPT_DIR/scripts/xdg-open"
export NO_AT_BRIDGE=1

# GPU selection (NVIDIA is preferred when present; override in config.sh).
if [ -n "${FUSION_VK_ICD:-}" ]; then
    export VK_ICD_FILENAMES="$FUSION_VK_ICD"
elif command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
    export VK_ICD_FILENAMES="${VK_ICD_FILENAMES:-/usr/share/vulkan/icd.d/nvidia_icd.json}"
    export PW_GPU_USE="${PW_GPU_USE:-$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -n1)}"
fi
if [ -n "${FUSION_PW_GPU:-}" ]; then
    export PW_GPU_USE="$FUSION_PW_GPU"
fi

# Use native d3d11/dxgi (DXVK) when installed, otherwise WineD3D/OpenGL.
DXVK_MODE="${FUSION_DXVK:-auto}"
if [ "$DXVK_MODE" = "auto" ]; then
    DLL="$FUSION_PREFIX/drive_c/windows/system32/d3d11.dll"
    if [ -f "$DLL" ] && [ "$(stat -c%s "$DLL" 2>/dev/null || echo 0)" -gt 2000000 ]; then
        DXVK_MODE=1
    else
        DXVK_MODE=0
    fi
fi
if [ "$DXVK_MODE" = "1" ]; then
    export WINEDLLOVERRIDES="d3d11=n;dxgi=n;bcp47langs="
else
    export WINEDLLOVERRIDES="bcp47langs="
fi

# WebView2 / Chromium fixes (sign-in window).
export WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS="--no-sandbox --disable-gpu --disable-gpu-compositing"
export QTWEBENGINE_DISABLE_SANDBOX=1
export QTWEBENGINE_CHROMIUM_FLAGS="--disable-gpu --no-sandbox --disable-gpu-compositing"
export __GL_THREADED_OPTIMIZATIONS=0
export mesa_glthread=false

"$FUSION_WINE" reg add 'HKCU\Software\Wine\AppDefaults\msedgewebview2.exe' \
    /v Version /t REG_SZ /d win8 /f >/dev/null 2>&1 || true

LAUNCHER="$(find "$FUSION_PREFIX" -name Fusion360.exe 2>/dev/null | sort -r | head -n1)"
if [ -z "$LAUNCHER" ]; then
    echo "Fusion360.exe was not found in $FUSION_PREFIX. Re-run install.sh." >&2
    exit 1
fi
echo "=== $(date -Is) launching: $LAUNCHER" >>"$LOG"

X11_FIXES=0
if python3 -c "import Xlib" >/dev/null 2>&1; then
    X11_FIXES=1
fi

PIDS=""
if [ "$X11_FIXES" = "1" ]; then
    python3 -u "$SCRIPT_DIR/scripts/fusion-dialog-fix.py" >>"$LOG" 2>&1 &
    PIDS="$PIDS $!"
    python3 -u "$SCRIPT_DIR/scripts/fusion-hide-panels.py" >>"$LOG" 2>&1 &
    PIDS="$PIDS $!"
fi

cleanup() {
    for pid in $PIDS; do
        kill "$pid" 2>/dev/null || true
    done
}
trap cleanup EXIT

if [ "$#" -gt 0 ]; then
    "$FUSION_WINE" "$LAUNCHER" "$@" >>"$LOG" 2>&1
else
    "$FUSION_WINE" "$LAUNCHER" >>"$LOG" 2>&1
fi

cleanup
exit 0
