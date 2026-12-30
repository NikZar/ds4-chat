#!/bin/sh
# Build "build/Dwarfshell.app", signed for this Mac only.
set -eu
cd "$(dirname "$0")"
version=$(cat VERSION)
texts="$PWD/.build/texts"
mkdir -p "$texts"
swift build -c release --product DwarfshellMac -Xswiftc -emit-localized-strings -Xswiftc -emit-localized-strings-path -Xswiftc "$texts"
# New texts of the app enter the catalog, still to be translated: "swift test" lists them.
set --
for f in "$texts"/*.stringsdata; do set -- "$@" --stringsdata "$f"; done
xcrun xcstringstool sync translations/Localizable.xcstrings "$@"
app="build/Dwarfshell.app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/DwarfshellMac" "$app/Contents/MacOS/Dwarfshell"
rm -rf "$app/Contents/Resources/workshop"
mkdir -p "$app/Contents/Resources"
cp -R workshop "$app/Contents/Resources/workshop"
# ds4 comes along, so that nobody has to install it. Without the Internet the first time, the app looks for one on the Mac.
./bundle-ds4.sh "$PWD/$app/Contents/Resources/ds4" || { rm -rf "$app/Contents/Resources/ds4"; echo "Built without ds4"; }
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
<key>CFBundleExecutable</key><string>Dwarfshell</string>
<key>CFBundleIdentifier</key><string>it.zarzani.niko.dwarfshell</string>
<key>CFBundleName</key><string>Dwarfshell</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIconName</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>CFBundleDevelopmentRegion</key><string>en</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSMicrophoneUsageDescription</key><string>To dictate messages. The audio stays on this Mac and is not saved.</string>
<key>NSDesktopFolderUsageDescription</key><string>To work in the folder you have chosen for a light project.</string>
<key>NSDocumentsFolderUsageDescription</key><string>To work in the folder you have chosen for a light project.</string>
<key>NSDownloadsFolderUsageDescription</key><string>To work in the folder you have chosen for a light project.</string>
<key>NSRemovableVolumesUsageDescription</key><string>To work in the folder you have chosen for a light project.</string>
<key>NSLocalNetworkUsageDescription</key><string>To let your paired iPhone find this Mac. The two talk directly.</string>
<key>NSBonjourServices</key><array><string>_dwarfshell._tcp</string></array>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
P
# With the files of sign-setup.sh the app can use iCloud to notify the iPhone.
rm -f "$app/Contents/embedded.provisionprofile"
if [ -f signing/embedded.provisionprofile ]; then
  cp signing/embedded.provisionprofile "$app/Contents/"
  who=$(cat signing/identity)
  [ ! -f "$app/Contents/Resources/ds4/ds4-server" ] || codesign --force --options runtime --sign "$who" "$app/Contents/Resources/ds4/ds4-server"
  codesign --force --sign "$who" --entitlements signing/Mac.entitlements "$app"
else codesign --force --sign - "$app"; fi
# macOS reads the Info.plist again only if the app itself looks newer. Otherwise it may
# refuse what has changed there, such as the service the iPhone looks for.
touch "$app"
echo "$app"
