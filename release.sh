#!/bin/sh
# Makes "build/Dwarfshell.dmg", the download for everybody: signed with a Developer ID,
# approved by Apple (notarized) and ready to open on any Mac. It publishes nothing.
#
#   ./release.sh          the real one
#   ./release.sh --test   same steps without certificate and Apple, only to try them
#
# Once, before the first time:
# 1. Xcode, Settings, Accounts, your team, Manage Certificates, +, "Developer ID Application".
# 2. xcrun notarytool store-credentials dwarfshell
#    It asks for the Apple Account, an app-specific password and the team, and keeps them in the Keychain.
set -eu
cd "$(dirname "$0")"
profile=dwarfshell
test=; [ "${1:-}" != --test ] || test=1
if [ -n "$test" ]; then who=-; stamp=--timestamp=none
else
  who=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
  [ -n "$who" ] || { echo "No Developer ID Application certificate: see the top of this file."; exit 1; }
  xcrun notarytool history --keychain-profile $profile >/dev/null 2>&1 || { echo "No access to Apple's approval: see the top of this file."; exit 1; }
  stamp=--timestamp
fi

./build.sh
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir "$work/disk"
app="$work/disk/Dwarfshell.app"
ditto build/Dwarfshell.app "$app"
[ -x "$app/Contents/Resources/ds4/ds4-server" ] || { echo "ds4 is not in the app."; exit 1; }
# iCloud works only with a profile for this Mac: the download does without it.
rm -f "$app/Contents/embedded.provisionprofile"
xattr -cr "$app"
cat > "$work/app.entitlements" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.device.audio-input</key><true/></dict></plist>
P
# A new signature does not erase the old one: pieces of it, with the email of the developer, would stay in the file.
codesign --remove-signature "$app/Contents/Resources/ds4/ds4-server"
codesign --remove-signature "$app"
# The symbols for debugging hold the folders of the Mac that built them.
strip -S -x "$app/Contents/MacOS/Dwarfshell" "$app/Contents/Resources/ds4/ds4-server" 2>/dev/null
codesign --force --options runtime $stamp --sign "$who" "$app/Contents/Resources/ds4/ds4-server"
codesign --force --options runtime $stamp --sign "$who" --entitlements "$work/app.entitlements" "$app"
codesign --verify --deep --strict "$app"
# Nothing personal of who built it may go out.
if grep -rqaF -e "$HOME" -e "Apple Development:" "$app"; then echo "The app contains your home folder or your development certificate."; exit 1; fi

# Apple answers in a few minutes. The approval is then attached, so the first opening needs no Internet.
approve() {
  [ -z "$test" ] || return 0
  xcrun notarytool submit "$1" --keychain-profile $profile --wait --output-format json > "$work/answer.json"
  if [ "$(plutil -extract status raw "$work/answer.json")" != Accepted ]; then
    xcrun notarytool log "$(plutil -extract id raw "$work/answer.json")" --keychain-profile $profile
    exit 1
  fi
}
ditto -c -k --keepParent "$app" "$work/app.zip"
approve "$work/app.zip"
[ -n "$test" ] || xcrun stapler staple -q "$app"
ln -s /Applications "$work/disk/Applications"
dmg=build/Dwarfshell.dmg; [ -z "$test" ] || dmg=build/Dwarfshell-test.dmg
rm -f "$dmg"
hdiutil create -quiet -volname Dwarfshell -srcfolder "$work/disk" -fs HFS+ -format UDZO "$dmg"
if [ -z "$test" ]; then
  codesign $stamp --sign "$who" "$dmg"
  approve "$dmg"
  xcrun stapler staple -q "$dmg"
  # What the Mac of who downloads it will check.
  spctl --assess --type open --context context:primary-signature "$dmg"
  spctl --assess --type execute "$app"
fi
shasum -a 256 "$dmg"
