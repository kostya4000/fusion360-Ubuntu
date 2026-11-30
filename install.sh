#!/bin/bash
# Installer for Fusion 360 on Ubuntu with Wine + DXVK.
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/fusion360-ubuntu"
CONFIG="$CONFIG_DIR/config.sh"
STATE_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/fusion360-ubuntu"
FUSION_HOME="${FUSION_HOME:-$HOME/.fusion360-ubuntu}"
PREFIX="${FUSION_PREFIX:-$FUSION_HOME/prefix}"
WINE_BIN="${WINE_BIN:-}"
INSTALLER="${FUSION_INSTALLER:-$HOME/Downloads/Fusion Client Downloader.exe}"
DO_DXVK=1
DO_INSTALL=1
CHECK_ONLY=0
FORCE=0

FUSION_URL="https://dl.appstreaming.autodesk.com/production/installers/Fusion%20Client%20Downloader.exe"
WEBVIEW2_URL="https://go.microsoft.com/fwlink/p/?LinkId=2124701"
DXVK_API="https://api.github.com/repos/doitsujin/dxvk/releases/latest"

c_ok()   { printf '\033[1;32m[✓]\033[0m %s\n' "$*"; }
c_info() { printf '\033[1;34m[>]\033[0m %s\n' "$*"; }
c_warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*"; }
c_err()  { printf '\033[1;31m[✗]\033[0m %s\n' "$*" >&2; }
die()    { c_err "$*"; exit 1; }

usage() {
    cat <<EOF
Fusion 360 on Ubuntu - installer

Usage: ./install.sh [options]

Options:
  --wine PATH        Wine binary to use (default: autodetect)
  --prefix DIR       Wine prefix (default: $PREFIX)
  --installer FILE   Fusion Client Downloader .exe (default: $INSTALLER)
  --no-dxvk          Do not install DXVK (WineD3D/OpenGL fallback)
  --skip-install     Do not run the Autodesk installer (Fusion already installed)
  --force            Re-run the Autodesk installer even if Fusion is present
  --check            Only check the environment, change nothing
  -h, --help         Show this help

Environment:
  WINE_BIN, FUSION_PREFIX, FUSION_INSTALLER, FUSION_HOME
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --wine)        WINE_BIN="$2"; shift 2 ;;
        --prefix)      PREFIX="$2"; shift 2 ;;
        --installer)   INSTALLER="$2"; shift 2 ;;
        --no-dxvk)     DO_DXVK=0; shift ;;
        --skip-install) DO_INSTALL=0; shift ;;
        --force)       FORCE=1; shift ;;
        --check)       CHECK_ONLY=1; shift ;;
        -h|--help)     usage; exit 0 ;;
        *)             die "Unknown option: $1 (see --help)" ;;
    esac
done

command -v curl >/dev/null 2>&1 || die "curl is required"

# ---------------------------------------------------------------- Wine lookup
wine_version() { "$1" --version 2>/dev/null | sed -n 's/^wine-\([0-9][0-9.]*\).*/\1/p' | head -n1 | sed 's/\.$//'; }

find_wine() {
    if [ -n "$WINE_BIN" ]; then
        [ -x "$WINE_BIN" ] || die "Wine binary not executable: $WINE_BIN"
        printf '%s\n' "$WINE_BIN"
        return
    fi
    if command -v wine >/dev/null 2>&1; then
        command -v wine
        return
    fi
    # Portable Wine builds shipped with PortProton (common on this setup).
    local best="" best_ver=""
    for cand in "$HOME"/PortProton/data/dist/*/bin/wine; do
        [ -x "$cand" ] || continue
        local v; v="$(wine_version "$cand")"
        [ -n "$v" ] || continue
        if [ -z "$best_ver" ] || [ "$(printf '%s\n%s\n' "$best_ver" "$v" | sort -V | tail -n1)" = "$v" ]; then
            best="$cand"; best_ver="$v"
        fi
    done
    [ -n "$best" ] && printf '%s\n' "$best"
}

if [ -z "${WINE_BIN:-}" ]; then
    WINE_BIN="$(find_wine || true)"
fi
[ -n "$WINE_BIN" ] || die "Wine not found. Install Wine 10/11 (e.g. wine-staging) or pass --wine /path/to/wine"
WVER="$(wine_version "$WINE_BIN")"
[ -n "$WVER" ] || die "Could not determine Wine version for $WINE_BIN"
c_ok "Wine: $WINE_BIN (version $WVER)"
case "$WVER" in
    1[0-9].*|2[0-9].*) : ;;
    *) c_warn "Wine $WVER is old; Wine 10 or newer is recommended" ;;
esac

# ------------------------------------------------------------- dependencies
if python3 -c "import Xlib" >/dev/null 2>&1; then
    c_ok "python3-xlib found (window fixes enabled)"
    HAVE_XLIB=1
else
    HAVE_XLIB=0
    c_warn "python3-xlib is missing; dialog/panel fixes will be disabled"
    c_warn "Install it with: sudo apt install python3-xlib"
fi

if ls /usr/share/vulkan/icd.d/*.json >/dev/null 2>&1; then
    c_ok "Vulkan ICDs: $(ls /usr/share/vulkan/icd.d/*.json 2>/dev/null | xargs -n1 basename | paste -sd, -)"
else
    c_warn "No Vulkan ICD found; DXVK needs a working Vulkan driver"
fi

if command -v nvidia-smi >/dev/null 2>&1 && nvidia-smi -L >/dev/null 2>&1; then
    c_info "NVIDIA GPU detected: $(nvidia-smi --query-gpu=name --format=csv,noheader | head -n1)"
fi

FUSION_EXE="$(find "$PREFIX" -name Fusion360.exe 2>/dev/null | sort -r | head -n1 || true)"
if [ -n "$FUSION_EXE" ]; then
    c_ok "Fusion already installed: $FUSION_EXE"
fi
if [ -f "$INSTALLER" ]; then
    c_ok "Fusion installer: $INSTALLER"
else
    c_info "Fusion installer will be downloaded from Autodesk"
fi

if [ "$CHECK_ONLY" = "1" ]; then
    echo
    c_ok "Environment check complete (nothing was changed)"
    exit 0
fi

# ------------------------------------------------------------------- config
mkdir -p "$CONFIG_DIR" "$STATE_DIR" "$(dirname "$PREFIX")"
c_info "Prefix: $PREFIX"

DXVK_OK=0

# ------------------------------------------------------------------- prefix
if [ ! -d "$PREFIX/drive_c" ]; then
    c_info "Creating Wine prefix (this may take a minute)"
    WINEPREFIX="$PREFIX" "$WINE_BIN" wineboot -i >"$STATE_DIR/wineboot.log" 2>&1 \
        || die "wineboot failed (see $STATE_DIR/wineboot.log)"
    c_ok "Wine prefix created"
else
    c_ok "Using existing Wine prefix"
fi

# ---------------------------------------------------------- Fusion download
if [ ! -f "$INSTALLER" ]; then
    mkdir -p "$(dirname "$INSTALLER")"
    c_info "Downloading Autodesk Fusion installer"
    if ! curl -fL --retry 2 -A "Mozilla/5.0" -o "$INSTALLER" "$FUSION_URL"; then
        rm -f "$INSTALLER"
        die "Download failed. Autodesk blocks some regions (HTTP 403). Use a VPN or pass --installer /path/to/Fusion Client Downloader.exe"
    fi
fi
[ "$(head -c 2 "$INSTALLER" 2>/dev/null || true)" = "MZ" ] || die "Not a Windows executable: $INSTALLER"

# ------------------------------------------------------------ install Fusion
if [ -z "$FUSION_EXE" ] || [ "$FORCE" = "1" ]; then
    if [ "$DO_INSTALL" = "0" ]; then
        die "Fusion is not installed and --skip-install was given"
    fi
    c_info "Installing Fusion 360 (silent). This can take 10-25 minutes; do not interrupt."
    env WINEPREFIX="$PREFIX" \
        WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS="--no-sandbox --disable-gpu" \
        QTWEBENGINE_CHROMIUM_FLAGS="--no-sandbox --disable-gpu --disable-gpu-compositing" \
        QTWEBENGINE_DISABLE_SANDBOX=1 \
        WINEDLLOVERRIDES="bcp47langs=" \
        "$WINE_BIN" "$INSTALLER" --globalinstall --quiet \
        || c_warn "The Autodesk installer returned an error"
    FUSION_EXE="$(find "$PREFIX" -name Fusion360.exe 2>/dev/null | sort -r | head -n1 || true)"
    if [ -z "$FUSION_EXE" ]; then
        die "Fusion was not installed. Re-run install.sh, or run the GUI installer manually: WINEPREFIX=\"$PREFIX\" \"$WINE_BIN\" \"$INSTALLER\""
    fi
    c_ok "Fusion 360 installed: $FUSION_EXE"
else
    c_ok "Fusion 360 already installed (use --force to reinstall)"
fi

# --------------------------------------------------------------- WebView2
if ! find "$PREFIX" -iname msedgewebview2.exe -print -quit 2>/dev/null | grep -q .; then
    WV2="$HOME/Downloads/MicrosoftEdgeWebView2RuntimeInstallerX64.exe"
    c_info "WebView2 runtime is missing; installing it (needed for sign-in)"
    if [ ! -f "$WV2" ]; then
        curl -fL --retry 2 -o "$WV2" "$WEBVIEW2_URL" || c_warn "WebView2 download failed"
    fi
    if [ -f "$WV2" ]; then
        env WINEPREFIX="$PREFIX" WINEDLLOVERRIDES="bcp47langs=" \
            "$WINE_BIN" "$WV2" /silent /install || c_warn "WebView2 installer returned an error"
    fi
    if find "$PREFIX" -iname msedgewebview2.exe -print -quit 2>/dev/null | grep -q .; then
        c_ok "WebView2 installed"
    else
        c_warn "WebView2 not detected - the sign-in window may not work"
    fi
else
    c_ok "WebView2 runtime present"
fi

# ------------------------------------------------------------------- DXVK
if [ "$DO_DXVK" = "1" ]; then
    c_info "Installing DXVK (native d3d11/dxgi)"
    DXVK_TAG="$(curl -fsS -m 20 "$DXVK_API" 2>/dev/null | sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' | head -n1 || true)"
    DXVK_URL=""
    if [ -n "$DXVK_TAG" ]; then
        DXVK_URL="$(curl -fsS -m 20 "$DXVK_API" 2>/dev/null | sed -n 's#.*"browser_download_url": *"\([^"]*dxvk-[^"]*\.tar\.gz\)".*#\1#p' | head -n1 || true)"
    fi
    if [ -n "$DXVK_URL" ] && curl -fsSL -m 120 -o "$STATE_DIR/dxvk.tar.gz" "$DXVK_URL"; then
        rm -rf "$STATE_DIR/dxvk"
        mkdir -p "$STATE_DIR/dxvk"
        tar -xzf "$STATE_DIR/dxvk.tar.gz" -C "$STATE_DIR/dxvk"
        SYS32="$PREFIX/drive_c/windows/system32"
        for dll in d3d11.dll dxgi.dll d3d10core.dll; do
            src="$(find "$STATE_DIR/dxvk" -path "*/x64/$dll" -print -quit 2>/dev/null || true)"
            if [ -n "$src" ]; then
                [ -f "$SYS32/$dll.wine.bak" ] || cp -f "$SYS32/$dll" "$SYS32/$dll.wine.bak" 2>/dev/null || true
                cp -f "$src" "$SYS32/$dll"
            fi
        done
        DXVK_OK=1
        c_ok "DXVK $DXVK_TAG installed"
    else
        c_warn "DXVK download failed; falling back to WineD3D/OpenGL (3D canvas may stay white)"
    fi
else
    c_warn "DXVK skipped (--no-dxvk)"
fi

# --------------------------------------------------------------- registry
env WINEPREFIX="$PREFIX" "$WINE_BIN" reg add \
    'HKCU\Software\Wine\AppDefaults\msedgewebview2.exe' \
    /v Version /t REG_SZ /d win8 /f >/dev/null 2>&1 || true

# -------------------------------------------------------------- launchers
chmod +x "$REPO_DIR"/launch-fusion.sh "$REPO_DIR"/install.sh "$REPO_DIR"/uninstall.sh 2>/dev/null || true
chmod +x "$REPO_DIR"/scripts/xdg-open "$REPO_DIR"/handlers/*.sh "$REPO_DIR"/scripts/*.py 2>/dev/null || true

cat >"$CONFIG" <<EOF
# Fusion 360 on Ubuntu - configuration (generated by install.sh)
FUSION_WINE="$WINE_BIN"
FUSION_PREFIX="$PREFIX"
FUSION_DXVK=$DXVK_OK
# Override GPU selection if needed:
# FUSION_VK_ICD="/usr/share/vulkan/icd.d/nvidia_icd.json"
# FUSION_PW_GPU="NVIDIA GeForce RTX 3070 Laptop GPU"
EOF
chmod 600 "$CONFIG"

APPDIR="$HOME/.local/share/applications"
mkdir -p "$APPDIR"

cat >"$APPDIR/fusion360-ubuntu.desktop" <<EOF
[Desktop Entry]
Name=Autodesk Fusion 360
Comment=Fusion 360 on Linux (Wine + DXVK)
Exec="$REPO_DIR/launch-fusion.sh"
Type=Application
Categories=Graphics;3DGraphics;Engineering;
Terminal=false
StartupNotify=true
EOF

cat >"$APPDIR/adskidmgr.desktop" <<EOF
[Desktop Entry]
Name=Autodesk Identity Manager
Exec="$REPO_DIR/handlers/adskidmgr-handler.sh" %u
Type=Application
MimeType=x-scheme-handler/adskidmgr;
NoDisplay=true
EOF

cat >"$APPDIR/adsk-fusion360.desktop" <<EOF
[Desktop Entry]
Name=Fusion 360 URI Handler
Exec="$REPO_DIR/handlers/adsk-fusion360-handler.sh" %u
Type=Application
MimeType=x-scheme-handler/adsk;
NoDisplay=true
EOF

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APPDIR" >/dev/null 2>&1 || true
fi
if command -v xdg-mime >/dev/null 2>&1; then
    xdg-mime default adskidmgr.desktop x-scheme-handler/adskidmgr || true
    xdg-mime default adsk-fusion360.desktop x-scheme-handler/adsk || true
fi

c_ok "Launchers and URI handlers installed"
echo
c_ok "Installation complete"
echo "  Launch:  $REPO_DIR/launch-fusion.sh"
echo "  Prefix:  $PREFIX"
echo "  Config:  $CONFIG"
if [ "$HAVE_XLIB" = "0" ]; then
    c_warn "Install python3-xlib for dialog/panel fixes: sudo apt install python3-xlib"
fi
echo
c_info "First launch may take 1-2 minutes. Sign in through the browser when prompted."
