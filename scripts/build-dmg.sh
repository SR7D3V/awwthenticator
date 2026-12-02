#!/bin/bash
# Builds dist/Awwthenticator-<version>.dmg and its SHA-256 checksum.
set -euo pipefail
cd "$(dirname "$0")/.."
NAME=Awwthenticator
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' Resources/Info.plist)"
DMG="dist/$NAME-$VERSION.dmg"

STAGE="$(mktemp -d)"
MOUNT="/Volumes/$NAME"
cleanup() {
  if [ -d "$MOUNT" ]; then hdiutil detach "$MOUNT" -quiet || true; fi
  rm -rf "${STAGE:?}"
}
if [ -d "$MOUNT" ]; then echo "Eject the $NAME disk first, then run this again." >&2; exit 1; fi
trap cleanup EXIT

mkdir -p "$STAGE/disk/.background" dist
# Build outside the project: iCloud adds metadata that breaks the signature.
./scripts/build.sh dist "$STAGE/disk"
ln -s /Applications "$STAGE/disk/Applications"
swiftc -o "$STAGE/make-background" Sources/Awwthenticator/PixelArt.swift scripts/dmg/main.swift
"$STAGE/make-background" Resources/Fonts/PressStart2P-Regular.ttf "$STAGE/disk/.background/background.tiff"

hdiutil create -volname "$NAME" -srcfolder "$STAGE/disk" -fs HFS+ -format UDRW -ov -quiet "$STAGE/rw.dmg"
hdiutil attach "$STAGE/rw.dmg" -readwrite -noverify -noautoopen -quiet

# Finder stores the window layout on the disk. It may ask for permission the first time.
if ! osascript >/dev/null <<END
with timeout of 60 seconds
  tell application "Finder" to tell disk "$NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 140, 920, 644}
    set options to the icon view options of container window
    set arrangement of options to not arranged
    set icon size of options to 112
    set text size of options to 13
    set background picture of options to file ".background:background.tiff"
    set position of item "$NAME.app" of container window to {195, 210}
    set position of item "Applications" of container window to {525, 210}
    update without registering applications
    delay 1
    close
  end tell
end timeout
END
then echo "Warning: Finder couldn't arrange the window, so the DMG has a plain layout." >&2; fi
codesign --verify --strict --deep "$MOUNT/$NAME.app"
sync
hdiutil detach "$MOUNT" -quiet || { sleep 2; hdiutil detach "$MOUNT" -force -quiet; }
hdiutil convert "$STAGE/rw.dmg" -format UDZO -imagekey zlib-level=9 -ov -quiet -o "$DMG"

(cd dist && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
echo "Built $DMG"
