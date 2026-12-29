#!/bin/bash
# Builds build/NotchBoard.app from Sources/. Used by install.sh and by GitHub Actions.
#   scripts/build.sh              this Mac's chip only
#   scripts/build.sh --universal  Apple silicon + Intel, for releases
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="$(tr -d '[:space:]' < VERSION)"
APP="build/NotchBoard.app"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"

if [ "${1:-}" = "--universal" ]; then
  ARCHS="arm64 x86_64"
else
  ARCHS="$(uname -m)"
fi

BINS=()
for ARCH in $ARCHS; do
  echo "Building $ARCH..."
  OUT="build/NotchBoard-$ARCH"
  if ! xcrun swiftc -O -swift-version 5 -target "$ARCH-apple-macos13.0" \
      -o "$OUT" Sources/*.swift 2> "build/build-$ARCH.log"; then
    grep "error:" "build/build-$ARCH.log" || cat "build/build-$ARCH.log"
    echo "Build failed. Full log: $PWD/build/build-$ARCH.log"
    exit 1
  fi
  BINS+=("$OUT")
done
lipo -create "${BINS[@]}" -output "$APP/Contents/MacOS/NotchBoard"
rm -f "${BINS[@]}"

# Ad-hoc signature with the hardened runtime and only the entitlements the app needs.
codesign --force --options runtime --entitlements NotchBoard.entitlements --sign - "$APP"
codesign --verify --strict "$APP"
echo "Built $APP ($VERSION, $ARCHS)"
