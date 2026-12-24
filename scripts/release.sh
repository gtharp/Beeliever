#!/bin/bash
# Builds a signed, notarized Beeliever.app and zips it for a GitHub release.
#
# One-time setup:
#   1. Xcode > Settings > Accounts > Manage Certificates > + > Developer ID Application
#   2. xcrun notarytool store-credentials beeliever-notary
#
# NOTARY_PROFILE overrides the keychain profile name; SIGN_IDENTITY the certificate.
set -euo pipefail
cd "$(dirname "$0")/.."

PROFILE="${NOTARY_PROFILE:-beeliever-notary}"
IDENTITY="${SIGN_IDENTITY:-$(security find-identity -v -p codesigning \
  | awk '/Developer ID Application/ {print $2; exit}')}"
if [ -z "$IDENTITY" ]; then
  echo "error: no 'Developer ID Application' certificate found. See the setup notes in this script." >&2
  exit 1
fi
if ! xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null 2>&1; then
  echo "error: can't sign in to Apple's notary service with keychain profile '$PROFILE'." >&2
  echo "Run: xcrun notarytool store-credentials $PROFILE" >&2
  exit 1
fi

./scripts/build_app.sh

# Work outside ~/Documents, where iCloud can add attributes that break signing.
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
APP="$WORK/Beeliever.app"
ditto --noextattr --norsrc build/Beeliever.app "$APP"

codesign --force --options runtime --timestamp --sign "$IDENTITY" "$APP"
codesign --verify --strict --verbose=2 "$APP"

ditto -c -k --keepParent "$APP" "$WORK/upload.zip"
xcrun notarytool submit "$WORK/upload.zip" --keychain-profile "$PROFILE" --wait
# Fails here if Apple rejected the build.
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"

VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ZIP="build/Beeliever-$VERSION-apple-silicon.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
echo "Ready to upload: $ZIP"
shasum -a 256 "$ZIP"
