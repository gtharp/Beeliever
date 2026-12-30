#!/bin/bash
# Builds Beeliever.app (Apple silicon only) into ./build.
# Pass --install to copy it to /Applications. For a signed, notarized download,
# use scripts/release.sh instead.
set -euo pipefail
cd "$(dirname "$0")/.."

# With only the Command Line Tools installed, the newest SDK's SwiftUI needs a
# macro plugin that ships with Xcode, so prefer a macOS 26 SDK when present.
SDK=""
if xcode-select -p 2>/dev/null | grep -q "Xcode"; then
  SDK="$(xcrun --show-sdk-path)"
else
  SDK="$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.*sdk 2>/dev/null | sort -V | tail -1 || true)"
  [ -z "$SDK" ] && SDK="$(ls -d /Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk 2>/dev/null || true)"
fi
echo "Using SDK: ${SDK:-default}"

BUILD_FLAGS=(
  -c release
  --arch arm64
  -Xswiftc -Osize
  -Xswiftc -whole-module-optimization
  -Xlinker -dead_strip
)
SDKROOT="${SDK}" swift build "${BUILD_FLAGS[@]}"

APP="build/Beeliever.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(SDKROOT="${SDK}" swift build "${BUILD_FLAGS[@]}" --show-bin-path)/Beeliever" "$APP/Contents/MacOS/Beeliever"
strip -x "$APP/Contents/MacOS/Beeliever"

if [ ! -f build/AppIcon.icns ] || [ scripts/make_icon.swift -nt build/AppIcon.icns ]; then
  swift scripts/make_icon.swift build/AppIcon.iconset >/dev/null
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
  rm -rf build/AppIcon.iconset
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Beeliever</string>
  <key>CFBundleDisplayName</key><string>Beeliever</string>
  <key>CFBundleIdentifier</key><string>com.beeliever.mac</string>
  <key>CFBundleExecutable</key><string>Beeliever</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.3.1</string>
  <key>CFBundleVersion</key><string>6</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSArchitecturePriority</key><array><string>arm64</string></array>
  <key>LSUIElement</key><true/>
  <key>NSHumanReadableCopyright</key><string>GPL-3.0. Data from beestat (beestat.io).</string>
</dict>
</plist>
PLIST

# Files under ~/Documents can pick up Finder/iCloud xattrs that codesign rejects.
xattr -cr "$APP"
codesign --force --sign - "$APP" >/dev/null
echo "Built $APP"

if [ "${1:-}" = "--install" ]; then
  rm -rf /Applications/Beeliever.app
  cp -R "$APP" /Applications/
  echo "Installed to /Applications/Beeliever.app"
fi
