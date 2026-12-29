#!/bin/bash
# Builds NotchBoard on this Mac, installs it and opens it.
set -euo pipefail
cd "$(dirname "$0")"

if [ "$(uname)" != "Darwin" ]; then
  echo "This only runs on a Mac."; exit 1
fi
if [ "$(id -u)" = "0" ]; then
  echo "Run this as yourself, not with sudo."; exit 1
fi
if ! xcode-select -p >/dev/null 2>&1; then
  echo "Apple's Command Line Tools are needed. Finish the install window, then run this again."
  xcode-select --install || true
  exit 1
fi

bash scripts/build.sh
APP="build/NotchBoard.app"

DEST="/Applications"
if [ ! -w "$DEST" ]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
if pkill -x NotchBoard 2>/dev/null; then sleep 1; fi
rm -rf "$DEST/NotchBoard.app"
cp -R "$APP" "$DEST/"
open "$DEST/NotchBoard.app"
echo "Installed in $DEST. Move the pointer to the notch to open it."
