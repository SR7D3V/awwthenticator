#!/bin/bash
# Builds the app and installs the one copy at /Applications/Awwthenticator.app.
# "debug" instead makes .build/debug-app/Awwthenticator.app, which supports --demo.
# "dist <folder>" puts a copy for build-dmg.sh in <folder>: Apple silicon and Intel, with no certificate.
# .build is hidden, so Spotlight never lists it.
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${1:-release}"
CONFIG=release
ARCHS=()
case "$MODE" in
  release) DEST="/Applications" ;;
  debug) CONFIG=debug; DEST=".build/debug-app" ;;
  dist) DEST="${2:?Give a folder to build into}"; ARCHS=(--arch arm64 --arch x86_64); SIGN_IDENTITY=- ;;
  *) echo "Usage: $0 [release|debug|dist <folder>]" >&2; exit 1 ;;
esac

# Sign outside the project: iCloud-synced folders add metadata that codesign rejects.
STAGE="$(mktemp -d)"
trap 'rm -rf "${STAGE:?}"' EXIT
APP="$STAGE/Awwthenticator.app"

swift build -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"}
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c "$CONFIG" ${ARCHS[@]+"${ARCHS[@]}"} --show-bin-path)/Awwthenticator" "$APP/Contents/MacOS/"
# Debug symbols include local file paths, which don't belong in a download.
if [ "$MODE" = dist ]; then strip -S -x "$APP/Contents/MacOS/Awwthenticator"; fi
cp Resources/Info.plist "$APP/Contents/"
cp Resources/PrivacyInfo.xcprivacy "$APP/Contents/Resources/"
cp -R Resources/Fonts "$APP/Contents/Resources/"
swiftc -o "$STAGE/make-icon" Sources/Awwthenticator/PixelArt.swift scripts/icon/main.swift
"$STAGE/make-icon" "$STAGE/AppIcon.iconset"
iconutil -c icns "$STAGE/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"

# macOS ties Keychain and camera access to the app's signature. Requiring only the
# bundle ID and team, not one certificate, keeps that access when the certificate renews.
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning | awk 'NR==1 && /\)/ {print $2}')}"
if [ -z "$IDENTITY" ]; then
  echo "No valid signing certificate, so nothing was installed." >&2
  echo "Renew it in Xcode > Settings > Accounts > Manage Certificates, then run this again." >&2
  echo "SIGN_IDENTITY=- builds without one, but macOS will ask again for Keychain access after each build." >&2
  exit 1
fi
xattr -cr "$APP"
sign() { codesign --force --options runtime --entitlements Resources/Awwthenticator.entitlements --sign "$IDENTITY" "$@" "$APP"; }
if [ "$IDENTITY" = - ]; then
  sign
else
  # A secure timestamp (from Apple, needs internet) keeps the signature valid after the certificate expires.
  sign --timestamp || { echo "Warning: no timestamp, are you offline? Rebuild online before the certificate expires." >&2; sign --timestamp=none; }
  TEAM="$(codesign -dvv "$APP" 2>&1 | sed -n 's/^TeamIdentifier=//p')"
  if [[ "$TEAM" =~ ^[A-Z0-9]{10}$ ]]; then
    RULE="=designated => identifier \"com.awwthenticator.mac\" and anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\""
    sign --timestamp --requirements "$RULE" || sign --timestamp=none --requirements "$RULE"
  fi
fi
codesign --verify --strict "$APP"

mkdir -p "$DEST"
rm -rf "${DEST:?}/Awwthenticator.app"
ditto "$APP" "$DEST/Awwthenticator.app"
echo "Built $DEST/Awwthenticator.app"
