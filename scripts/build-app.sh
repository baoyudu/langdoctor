#!/bin/bash
# Builds build/LangDoctor.app.
#   --universal        arm64 + x86_64 (used for releases; default is this Mac's arch only)
#   --version X.Y.Z    stamp this version into Info.plist
#   --install          copy to /Applications and launch
set -euo pipefail
cd "$(dirname "$0")/.."

UNIVERSAL=0 INSTALL=0 VERSION=""
while [ $# -gt 0 ]; do
  case "$1" in
    --universal) UNIVERSAL=1 ;;
    --install) INSTALL=1 ;;
    --version) VERSION="$2"; shift ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
  shift
done

APP=build/LangDoctor.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

if [ "$UNIVERSAL" = 1 ]; then
  # `swift build --arch a --arch b` needs full Xcode; building each triple and merging works with
  # just the Command Line Tools.
  for arch in arm64 x86_64; do
    swift build -c release --triple "$arch-apple-macosx13.0"
  done
  lipo -create -output "$APP/Contents/MacOS/LangDoctor" \
    .build/arm64-apple-macosx/release/LangDoctor .build/x86_64-apple-macosx/release/LangDoctor
else
  swift build -c release
  cp .build/release/LangDoctor "$APP/Contents/MacOS/LangDoctor"
fi
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -n "$VERSION" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$APP/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi

# App icon from assets/icon.svg (best effort; Quick Look renders SVG).
if [ -f assets/icon.svg ]; then
  tmp=$(mktemp -d)
  if qlmanage -t -s 1024 -o "$tmp" assets/icon.svg >/dev/null 2>&1 && [ -f "$tmp/icon.svg.png" ]; then
    iconset="$tmp/AppIcon.iconset"
    mkdir -p "$iconset"
    for size in 16 32 128 256 512; do
      sips -z $size $size "$tmp/icon.svg.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
      sips -z $((size * 2)) $((size * 2)) "$tmp/icon.svg.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
    done
    iconutil -c icns "$iconset" -o "$APP/Contents/Resources/AppIcon.icns" || true
  fi
  rm -rf "$tmp"
fi

# Signing. macOS ties the Accessibility permission to the code signature: with ad-hoc signing
# ("-") every rebuild looks like a new app and the permission has to be granted again.
# Set SIGN_IDENTITY (or have an "Apple Development" certificate) to keep it across rebuilds.
IDENTITY="${SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Apple Development|Developer ID Application/ {print $2; exit}')
fi
codesign --force --deep --sign "${IDENTITY:--}" "$APP"
echo "Built $APP ($(lipo -archs "$APP/Contents/MacOS/LangDoctor"), signed with: ${IDENTITY:-ad-hoc})"

if [ "$INSTALL" = 1 ]; then
  pkill -x LangDoctor 2>/dev/null || true
  rm -rf /Applications/LangDoctor.app
  cp -R "$APP" /Applications/
  open /Applications/LangDoctor.app
  echo "Installed to /Applications/LangDoctor.app"
fi
