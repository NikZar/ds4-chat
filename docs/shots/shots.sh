#!/bin/sh
# Makes the pictures of the Mac app in docs/images/mac again.
# Usage: docs/shots/shots.sh         (chats, a light project, the settings)
#        docs/shots/shots.sh vm      (also an isolated project, made in the virtual machine and deleted at the end)
# It needs "build/Dwarfshell.app" (./build.sh). The window of a second Dwarfshell opens for a few
# minutes and closes by itself. Nothing of yours is read or changed: that app has its own data,
# its own preferences, and docs/shots/ds4-server in place of the model.
set -eu
cd "$(dirname "$0")/../.."
[ -d build/Dwarfshell.app ] || { echo "Run ./build.sh first"; exit 1; }
id=it.zarzani.niko.dwarfshell.shots
root="$PWD/.build/shots"
app="$root/Dwarfshell.app"
# Paths show in some pictures, so everything the app looks at is in a folder without the name of a person.
demo="/Users/Shared/Dwarfshell Demo"
work="$demo/app"

# The same app, with Shots.swift in it.
swift build -c release --product DwarfshellMac --scratch-path "$root/build" -Xswiftc -DSHOTS
rm -rf "$app" "$demo"
cp -R build/Dwarfshell.app "$app"
cp "$(swift build -c release --scratch-path "$root/build" --show-bin-path)/DwarfshellMac" "$app/Contents/MacOS/Dwarfshell"
# The real engine can never start from here.
rm -rf "$app/Contents/Resources/ds4" "$app/Contents/embedded.provisionprofile"
/usr/libexec/PlistBuddy -c "Set :CFBundleIdentifier $id" "$app/Contents/Info.plist"
codesign --force --sign - "$app" 2>/dev/null

# The stand-in for ds4, with two models where the app looks for them: one in use, one that waits.
mkdir -p "$work/ds4" "$work/out"
cp docs/shots/ds4-server docs/shots/replies.json "$work/ds4/"
# As large as the real ones, but empty: they take no room on the disk.
mkdir -p "$work/ds4/gguf"
nano=NemoChonk-Nano-95B-A7B-Preview-Q8_0
dd if=/dev/zero of="$work/ds4/gguf/$nano-TQ2-TQ2_5-block.gguf" bs=1 count=0 seek=36251665792 2>/dev/null
dd if=/dev/zero of="$work/ds4/gguf/$nano-MXFP4-Q2_K.gguf" bs=1 count=0 seek=49023321472 2>/dev/null
# The head says what the real one says: which model it is, and that it can guess the next words.
python3 - "$work/ds4/gguf/"*.gguf <<'P'
import struct, sys
text = lambda s: struct.pack("<Q", len(s)) + s
head = b"GGUF" + struct.pack("<IQQ", 3, 0, 2) + text(b"general.architecture") + struct.pack("<I", 8) + text(b"mistral5") \
    + text(b"mistral5.nextn_predict_layers") + struct.pack("<II", 4, 1)
for path in sys.argv[1:]:
    with open(path, "r+b") as f: f.write(head)
P
ln -s "gguf/$nano-TQ2-TQ2_5-block.gguf" "$work/ds4/ds4flash.gguf"

# The folder of the light project: five files with the names and the sizes of photos.
mkdir -p "$demo/Portfolio/photos"
for p in tram-28:900 market:1200 harbor:1800 lighthouse:2300 rooftops:3100; do
  head -c "$((${p#*:} * 1024))" /dev/urandom > "$demo/Portfolio/photos/${p%:*}.jpg"
done

defaults delete "$id" >/dev/null 2>&1 || true
defaults write "$id" folder "$work/ds4"
defaults write "$id" appearance light
defaults write "$id" showsSidebar -bool true
defaults write "$id" notifiesQuestions -bool false
defaults write "$id" notifiesEnd -bool false

[ "${1:-}" != vm ] || export DWARFSHELL_SHOTS_VM=1
DWARFSHELL_SHOTS="$work" DWARFSHELL_SHOTS_FOLDER="$demo/Portfolio" \
  "$app/Contents/MacOS/Dwarfshell" -AppleLanguages "(en)" -AppleLocale en_US > "$root/log" 2>&1 || true
grep SHOTS "$root/log" || true
defaults delete "$id" >/dev/null 2>&1 || true
# Pictures of a run that did not end well are not kept.
grep -q "SHOTS done" "$root/log" || { rm -rf "$demo"; echo "The pictures were not made: see $root/log"; exit 1; }

mkdir -p docs/images/mac
rm -rf "$root/checks"
for f in "$work"/out/*.png; do
  case "$(basename "$f")" in
    # Asked with DWARFSHELL_SHOTS_CHECKS=1: pictures to look at after a change, not for the guide. That run makes only these.
    check-*) mkdir -p "$root/checks"; cp "$f" "$root/checks/" ;;
    # Half the points of a Retina screen are enough on a page, and a third of the bytes.
    *) [ -n "${DWARFSHELL_SHOTS_CHECKS:-}" ] || sips -Z 1800 "$f" --out "docs/images/mac/$(basename "$f")" >/dev/null ;;
  esac
done
rm -rf "$demo"
ls docs/images/mac
