#!/bin/bash
#
# Builds MacDraw.app — a self-contained macOS app bundle.
#
# The bundle matters for more than convenience: macOS grants screen-recording
# permission per bundle identifier + signature. A bare executable gets an
# ephemeral identity and the permission prompt never appears reliably.
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

APP_NAME="MacDraw"
BUILD_DIR="$ROOT/.build"
APP_DIR="$ROOT/dist/$APP_NAME.app"

echo "==> Building release binary"
swift build -c release --disable-sandbox

BINARY="$(swift build -c release --disable-sandbox --show-bin-path)/$APP_NAME"
if [[ ! -x "$BINARY" ]]; then
    echo "error: binary not found at $BINARY" >&2
    exit 1
fi

echo "==> Assembling $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"

cp "$BINARY" "$APP_DIR/Contents/MacOS/$APP_NAME"

echo "==> Copying resources"
# App icon. Regenerate the .icns if it is missing (or if the source iconset
# is newer than the compiled file).
if [[ ! -f "$ROOT/Resources/AppIcon.icns" || "$ROOT/Resources/AppIcon.iconset" -nt "$ROOT/Resources/AppIcon.icns" ]]; then
    echo "    generating app icon"
    PYTHON="${PYTHON:-python3}"
    if "$PYTHON" -c "import PIL" 2>/dev/null; then
        "$PYTHON" "$ROOT/Scripts/make-icon.py" "$ROOT/Resources"
        iconutil -c icns "$ROOT/Resources/AppIcon.iconset" -o "$ROOT/Resources/AppIcon.icns"
    else
        echo "    warning: Pillow not installed, using existing AppIcon.icns" >&2
    fi
fi

if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
    cp "$ROOT/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
else
    echo "    warning: Resources/AppIcon.icns missing, run Scripts/make-icon.py" >&2
fi

# Info.plist
cat > "$APP_DIR/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>
    <string>MacDraw</string>
    <key>CFBundleDisplayName</key>
    <string>MacDraw</string>
    <key>CFBundleExecutable</key>
    <string>MacDraw</string>
    <key>CFBundleIdentifier</key>
    <string>tech.javai.macdraw</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.2.0</string>
    <key>CFBundleVersion</key>
    <string>2</string>
    <key>LSMinimumSystemVersion</key>
    <string>13.0</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
    <!-- Accessory app: no Dock icon, no menu bar. -->
    <key>LSUIElement</key>
    <true/>
    <!-- Required so the app can draw over other applications. -->
    <key>NSAppleEventsUsageDescription</key>
    <string>MacDraw 需要访问辅助功能权限以在任意应用上方绘制标注。</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>MacDraw 需要屏幕录制权限以在屏幕上叠加标注层。</string>
</dict>
</plist>
PLIST

plutil -lint "$APP_DIR/Contents/Info.plist" > /dev/null

echo "==> Signing (ad-hoc)"
# Ad-hoc signing gives the bundle a stable identity so the TCC permission
# prompt works. Replace with a Developer ID identity for distribution.
# The designated requirement MUST be pinned to the bundle identifier, not to
# the code's cdhash.
#
# macOS records the Accessibility (and Screen Recording) grants against the
# designated requirement of the binary that was on disk when the user clicked
# "Allow". With the default ad-hoc signature that requirement is
# `cdhash H"..."`, which changes on *every* rebuild — so every new build
# silently loses the permission and the in-app shortcuts (Esc, R, ⌃\, …) stop
# working, with no error shown to the user.
#
# Pinning the requirement to the identifier keeps the grant valid across
# rebuilds. A shipped release should sign with a Developer ID and use
# `anchor apple generic` instead; see the README for the details.
SIGN_ID="tech.javai.macdraw"
REQUIREMENT="=designated => identifier \"$SIGN_ID\""

codesign --force --sign - --options runtime \
    --timestamp=none \
    -r "$REQUIREMENT" \
    "$APP_DIR" 2>/dev/null \
    || codesign --force --sign - -r "$REQUIREMENT" "$APP_DIR"

codesign --verify --deep --strict "$APP_DIR" && echo "    signature valid"
echo "    designated requirement: $(codesign -d -r- "$APP_DIR" 2>/dev/null | tail -1)"

echo "==> Done: $APP_DIR"
echo
echo "Run it with:  open \"$APP_DIR\""
echo "The app has no Dock icon. Press Cmd+1 to toggle annotation mode."
