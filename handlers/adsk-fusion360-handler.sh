#!/bin/bash
# adsk:// URI handler - lets Autodesk web pages hand URIs back to Fusion.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
exec "$REPO_DIR/launch-fusion.sh" "$@"
