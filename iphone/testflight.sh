#!/bin/zsh
# Sends the iPhone app to TestFlight: "iphone/testflight.sh". Your Apple Account must be in Xcode, and the app
# must already exist in App Store Connect. With "--test" it only builds, without signing or sending.
set -euo pipefail
cd "$(dirname "$0")"
test=; [ "${1:-}" != --test ] || test=1
out=../build/testflight; archive=$out/Dwarfshell.xcarchive
rm -rf "$out"; mkdir -p "$out"

# With no file at all, Xcode would still use the one in "Local.xcconfig".
echo '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict/></plist>' > "$out/none.entitlements"
# Without iCloud: the notices need the Mac's app and the iPhone's to share a private container, and those
# who download Dwarfshell have no such Mac app. Each upload needs a higher build number: the date is one.
settings=(CLOUD_CONTAINER= CODE_SIGN_ENTITLEMENTS="$out/none.entitlements" CURRENT_PROJECT_VERSION="$(date -u +%Y%m%d.%H%M)")
if [ -n "$test" ]; then settings+=(CODE_SIGNING_ALLOWED=NO); else settings+=(-allowProvisioningUpdates); fi
xcodebuild -quiet -project Dwarfshell.xcodeproj -scheme Dwarfshell -configuration Release \
  -destination generic/platform=iOS -derivedDataPath "$out/work" -archivePath "$archive" archive "${settings[@]}"

app=$archive/Products/Applications/Dwarfshell.app
[ -f "$app/PrivacyInfo.xcprivacy" ] || { echo "The privacy declaration is missing."; exit 1; }
[ -z "$(plutil -extract CloudContainer raw "$app/Info.plist")" ] || { echo "iCloud is still on."; exit 1; }
if grep -rqaF -e "$HOME" "$app"; then echo "The app contains your home folder."; exit 1; fi
echo "Built: $(plutil -extract CFBundleShortVersionString raw "$app/Info.plist") ($(plutil -extract CFBundleVersion raw "$app/Info.plist"))"
[ -z "$test" ] || exit 0

team=$(xcodebuild -project Dwarfshell.xcodeproj -scheme Dwarfshell -showBuildSettings 2>/dev/null | awk '$1 == "DEVELOPMENT_TEAM" { print $3; exit }')
cat > "$out/options.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>method</key><string>app-store-connect</string>
<key>destination</key><string>upload</string>
<key>teamID</key><string>$team</string>
<key>manageAppVersionAndBuildNumber</key><false/>
</dict></plist>
P
xcodebuild -exportArchive -archivePath "$archive" -exportPath "$out" -exportOptionsPlist "$out/options.plist" -allowProvisioningUpdates
