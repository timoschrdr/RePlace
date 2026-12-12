#!/bin/zsh
# Builds RePlace. for release, signs it with the local certificate and packs it into release/.
# Run scripts/create-signing-identity.sh once before.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="${SIGNING_NAME:-RePlace Release Signing}"
KEYCHAIN="${SIGNING_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
BUILD=build/release

# The fingerprint instead of the name, so another certificate with the same name is never used.
HASH=$(security find-certificate -c "$NAME" -Z "$KEYCHAIN" 2>/dev/null | awk '/SHA-1 hash/ { print $NF; exit }')
if [[ -z "$HASH" ]]; then
    echo "No certificate \"$NAME\" found. Run scripts/create-signing-identity.sh first." >&2
    exit 1
fi

xcodebuild build -quiet -project RePlace.xcodeproj -scheme RePlace -configuration Release \
    -destination 'generic/platform=macOS' -derivedDataPath "$BUILD"
APP="$BUILD/Build/Products/Release/RePlace..app"

# The requirement names the app and this certificate. macOS stores it with a permission, so the
# next release signed the same way counts as the same app.
ID=$(defaults read "$PWD/$APP/Contents/Info" CFBundleIdentifier)
VERSION=$(defaults read "$PWD/$APP/Contents/Info" CFBundleShortVersionString)
codesign --force --options runtime --timestamp=none --entitlements RePlace.entitlements \
    --keychain "$KEYCHAIN" --sign "$HASH" \
    --requirements "=designated => identifier \"$ID\" and certificate leaf = H\"$HASH\"" "$APP"
codesign --verify --strict "$APP"

mkdir -p release
ZIP="release/RePlace-$VERSION-macOS.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
(cd release && shasum -a 256 "${ZIP:t}" > "${ZIP:t}.sha256")
codesign -d -r- "$APP" 2>&1 | grep designated
rm -rf "$BUILD"  # a few hundred MB of intermediate files; the ZIP holds the finished app
rmdir build 2>/dev/null || true
echo "Ready: $ZIP"
