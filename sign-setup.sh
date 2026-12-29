#!/bin/sh
# Once a year, only for notifications with the iPhone app closed: asks Apple for
# the permission to use iCloud in the Mac app and keeps it in "signing", which Git
# ignores. Needs Xcode with a paid developer account, and xcodegen. It adds the app,
# its iCloud container and THIS MAC, as a development device, to that account.
set -eu
cd "$(dirname "$0")"
read_setting() { sed -n "s/^$1 *= *//p" iphone/Local.xcconfig | tail -1; }
team=$(read_setting DEVELOPMENT_TEAM); container=$(read_setting CLOUD_CONTAINER)
[ -n "$team" ] && [ -n "$container" ] || { echo "Write DEVELOPMENT_TEAM and CLOUD_CONTAINER in iphone/Local.xcconfig first."; exit 1; }
id=${container#iCloud.}
tmp=$(mktemp -d); trap 'rm -r "$tmp"' EXIT
echo 'import SwiftUI
@main struct A: App { var body: some Scene { WindowGroup { EmptyView() } } }' > "$tmp/a.swift"
cat > "$tmp/project.yml" <<P
name: Sign
targets:
  Sign:
    type: application
    platform: macOS
    deploymentTarget: "15.0"
    sources: [a.swift]
    settings: { DEVELOPMENT_TEAM: $team, PRODUCT_BUNDLE_IDENTIFIER: $id, GENERATE_INFOPLIST_FILE: YES, CODE_SIGN_STYLE: Automatic, SWIFT_VERSION: "6.0" }
    entitlements:
      path: s.entitlements
      properties: { com.apple.developer.icloud-services: [CloudKit], com.apple.developer.icloud-container-identifiers: [$container] }
P
(cd "$tmp" && xcodegen -q)
xcodebuild -project "$tmp/Sign.xcodeproj" -scheme Sign -destination "platform=macOS" -derivedDataPath "$tmp/dd" \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration build > "$tmp/log" 2>&1 || { grep error: "$tmp/log" || tail -5 "$tmp/log"; exit 1; }
made="$tmp/dd/Build/Products/Debug/Sign.app"
mkdir -p signing
cp "$made/Contents/embedded.provisionprofile" signing/
codesign -d --entitlements - --xml "$made" 2>/dev/null > signing/Mac.entitlements
plutil -remove 'com\.apple\.security\.get-task-allow' signing/Mac.entitlements 2>/dev/null || true
codesign -dvv "$made" 2>&1 | sed -n 's/^Authority=//p' | head -1 > signing/identity
echo "Ready: run ./build.sh"
