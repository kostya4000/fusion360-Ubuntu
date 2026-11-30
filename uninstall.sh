#!/bin/bash
# Remove the Fusion 360 Wine prefix and this project's desktop entries.
set -euo pipefail

CONFIG="${XDG_CONFIG_HOME:-$HOME/.config}/fusion360-ubuntu/config.sh"
STATE="${XDG_STATE_HOME:-$HOME/.local/state}/fusion360-ubuntu"
APPDIR="$HOME/.local/share/applications"

PREFIX="$HOME/.fusion360-ubuntu/prefix"
if [ -f "$CONFIG" ]; then
    # shellcheck disable=SC1090
    . "$CONFIG"
    PREFIX="${FUSION_PREFIX:-$PREFIX}"
fi

echo "Removing Fusion prefix: $PREFIX"
rm -rf "$PREFIX"
rm -rf "$HOME/.fusion360-ubuntu"
rm -rf "${XDG_CONFIG_HOME:-$HOME/.config}/fusion360-ubuntu"
rm -rf "$STATE"

rm -f "$APPDIR/fusion360-ubuntu.desktop" \
      "$APPDIR/adskidmgr.desktop" \
      "$APPDIR/adsk-fusion360.desktop"

if command -v update-desktop-database >/dev/null 2>&1; then
    update-desktop-database "$APPDIR" >/dev/null 2>&1 || true
fi

echo "Done. The repository itself was kept."
echo "Downloaded Fusion/WebView2 installers are left in ~/Downloads."
