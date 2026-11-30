#!/usr/bin/env bash
set -euo pipefail

APP_NAME="Lookout"
BUNDLE_ID="local.lookout.menubar"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DIST_DIR="$SCRIPT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"

echo "Building $APP_NAME (release)..."
cd "$SCRIPT_DIR"
swift build -c release --disable-sandbox

BIN_PATH="$SCRIPT_DIR/.build/release/$APP_NAME"
if [[ ! -f "$BIN_PATH" ]]; then
    echo "Error: compiled binary not found at $BIN_PATH" >&2
    exit 1
fi

echo "Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

# Ad-hoc sign so macOS runs the local bundle cleanly
codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true

echo "Built: $APP_BUNDLE"

if [[ "${1:-}" == "--install" ]]; then
    TARGET="/Applications/$APP_NAME.app"
    echo "Installing to $TARGET..."
    rm -rf "$TARGET"
    cp -R "$APP_BUNDLE" "$TARGET"
    echo "Installed! Launch with: open \"$TARGET\""
elif [[ "${1:-}" == "--run" ]]; then
    if pgrep -x "$APP_NAME" >/dev/null 2>&1; then
        pkill -x "$APP_NAME" 2>/dev/null || true
        for _ in {1..20}; do
            pgrep -x "$APP_NAME" >/dev/null 2>&1 || break
            sleep 0.1
        done
    fi
    open "$APP_BUNDLE"
    echo "Launched $APP_NAME"
elif [[ "${1:-}" == "--dmg" ]]; then
    DMG_PATH="$DIST_DIR/${APP_NAME}.dmg"
    DMG_STAGING="$DIST_DIR/dmg-staging"
    rm -rf "$DMG_STAGING" "$DMG_PATH"
    mkdir -p "$DMG_STAGING"
    cp -R "$APP_BUNDLE" "$DMG_STAGING/$APP_NAME.app"
    ln -s /Applications "$DMG_STAGING/Applications"
    hdiutil create -volname "$APP_NAME" -srcfolder "$DMG_STAGING" -ov -format UDZO "$DMG_PATH" >/dev/null
    rm -rf "$DMG_STAGING"
    echo "DMG created: $DMG_PATH"
elif [[ "${1:-}" == "--release" ]]; then
    VERSION="0.1.0"
    ARCH="$(uname -m)"
    ZIP_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}-${ARCH}.zip"
    rm -f "$ZIP_PATH"
    ditto -c -k --sequesterRsrc --keepParent "$APP_BUNDLE" "$ZIP_PATH"
    echo "Release archive: $ZIP_PATH"
fi
