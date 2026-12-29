#!/bin/sh
# Build "build/DS4 Chat.app", signed for this Mac only.
set -eu
cd "$(dirname "$0")"
swift build -c release --product DS4Chat
app="build/DS4 Chat.app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/DS4Chat" "$app/Contents/MacOS/DS4Chat"
rm -rf "$app/Contents/Resources/workshop"
mkdir -p "$app/Contents/Resources"
cp -R workshop "$app/Contents/Resources/workshop"
rm -rf "$app/Contents/Resources/licenses"
cp -R licenses "$app/Contents/Resources/licenses"
cp icona/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# The icon that follows light and dark needs Xcode. Without it, only the light one.
parts=$(mktemp -d)
if xcrun actool icona/AppIcon.icon --compile "$parts" --platform macosx --minimum-deployment-target 15.0 \
    --app-icon AppIcon --output-partial-info-plist "$parts/p.plist" >/dev/null 2>&1 && [ -f "$parts/Assets.car" ]; then
  cp "$parts/Assets.car" "$app/Contents/Resources/Assets.car"
else rm -f "$app/Contents/Resources/Assets.car"; fi
rm -r "$parts"
cat > "$app/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DS4Chat</string>
<key>CFBundleIdentifier</key><string>local.ds4chat</string>
<key>CFBundleName</key><string>DS4 Chat</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleDevelopmentRegion</key><string>it</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>Per dettare i messaggi. L'audio resta su questo Mac e non viene salvato.</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
codesign --force --sign - "$app"
echo "$app"
