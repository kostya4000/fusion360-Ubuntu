#!/bin/bash
# adskidmgr:// URI handler - passes the browser sign-in result back to Fusion.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/fusion360-ubuntu/config.sh"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/fusion360-ubuntu"
mkdir -p "$STATE"

# shellcheck disable=SC1090
[ -f "$CONFIG" ] || { echo "Run install.sh first" >&2; exit 1; }
. "$CONFIG"
: "${FUSION_WINE:?}" "${FUSION_PREFIX:?}"

export WINEPREFIX="$FUSION_PREFIX"
export FUSION_STATE_DIR="$STATE"
export PATH="$REPO_DIR/scripts:$PATH"
export BROWSER="$REPO_DIR/scripts/xdg-open"
export NO_AT_BRIDGE=1
export WINEDLLOVERRIDES="bcp47langs="
export WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS="--no-sandbox --disable-gpu --disable-gpu-compositing"
export QTWEBENGINE_DISABLE_SANDBOX=1
export QTWEBENGINE_CHROMIUM_FLAGS="--disable-gpu --no-sandbox --disable-gpu-compositing"

IDM="$(find "$FUSION_PREFIX" -name AdskIdentityManager.exe 2>/dev/null | sort -r | head -n1)"
if [ -z "$IDM" ]; then
    echo "AdskIdentityManager.exe not found in $FUSION_PREFIX" >>"$STATE/handlers.log"
    exit 1
fi

"$FUSION_WINE" reg add 'HKCU\Software\Wine\AppDefaults\msedgewebview2.exe' \
    /v Version /t REG_SZ /d win8 /f >/dev/null 2>&1 || true

echo "=== $(date -Is) adskidmgr: $1" >>"$STATE/handlers.log"
exec "$FUSION_WINE" "$IDM" "$1" >>"$STATE/handlers.log" 2>&1
