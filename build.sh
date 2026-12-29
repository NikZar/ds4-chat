#!/bin/sh
# Build "build/DS4 Chat.app", signed for this Mac only.
set -eu
cd "$(dirname "$0")"
version=$(cat VERSION)
texts="$PWD/.build/texts"
mkdir -p "$texts"
swift build -c release --product DS4Chat -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$texts"
# New texts of the app enter the catalog, still to be translated: "swift test" lists them.
set --
for f in "$texts"/*.stringsdata; do set -- "$@" --stringsdata "$f"; done
xcrun xcstringstool sync translations/Localizable.xcstrings "$@"
app="build/DS4 Chat.app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/DS4Chat" "$app/Contents/MacOS/DS4Chat"
rm -rf "$app/Contents/Resources/workshop"
mkdir -p "$app/Contents/Resources"
cp -R workshop "$app/Contents/Resources/workshop"
rm -rf "$app/Contents/Resources/licenses"
cp -R licenses "$app/Contents/Resources/licenses"
cp CREDITS.md LICENSE "$app/Contents/Resources/"
rm -rf "$app/Contents/Resources/"*.lproj
for f in translations/*.xcstrings; do xcrun xcstringstool compile "$f" --output-directory "$app/Contents/Resources"; done
cp icon/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# The icon that follows light and dark needs Xcode. Without it, only the light one.
parts=$(mktemp -d)
if xcrun actool icon/AppIcon.icon --compile "$parts" --platform macosx --minimum-deployment-target 15.0 \
    --app-icon AppIcon --output-partial-info-plist "$parts/p.plist" >/dev/null 2>&1 && [ -f "$parts/Assets.car" ]; then
  cp "$parts/Assets.car" "$app/Contents/Resources/Assets.car"
else rm -f "$app/Contents/Resources/Assets.car"; fi
rm -r "$parts"
cat > "$app/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>DS4Chat</string>
<key>CFBundleIdentifier</key><string>local.ds4chat</string>
<key>CFBundleName</key><string>DS4 Chat</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>To dictate messages. The audio stays on this Mac and is not saved.</string>
<key>NSLocalNetworkUsageDescription</key><string>To let your paired iPhone find this Mac. Nothing leaves your network.</string>
<key>NSBonjourServices</key><array><string>_ds4chat._tcp</string></array>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
codesign --force --sign - "$app"
echo "$app"
