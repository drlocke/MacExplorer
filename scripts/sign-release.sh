#!/bin/zsh
# Signs build/Products.noindex/MacExplorer.app with a Developer ID, notarizes and staples it, packs
# it into build/MacExplorer-<version>.dmg, then signs, notarizes and staples the disk image. Users
# can open the result without any Gatekeeper prompt.
#
#   DISTRIBUTION=1 scripts/build.sh && scripts/sign-release.sh     (or: make signed-dmg)
#
# The release workflow (.github/workflows/release.yml) runs it for every tag vX.Y.Z. Credentials
# never live in the repository; they come from the environment:
#
#   SIGNING_IDENTITY   optional: the "Developer ID Application: <Name> (<TEAMID>)" identity or its
#                      SHA-1 hash; default: the only Developer ID Application identity found
#   SIGNING_KEYCHAIN   optional: the keychain that holds it (CI uses a temporary keychain)
#   Notarization, either
#     NOTARY_PROFILE   a notarytool keychain profile (xcrun notarytool store-credentials), or
#     NOTARY_KEY_PATH, NOTARY_KEY_ID, NOTARY_ISSUER_ID
#                      an App Store Connect API key (.p8 file, key ID, issuer ID)
set -euo pipefail
ROOT=${0:A:h:h}
cd "$ROOT"

APP=build/Products.noindex/MacExplorer.app
WORK=build/release
fail() { echo "✗ $*"; exit 1; }
step() { echo "▸ $*"; }

[[ -d "$APP" ]] || fail "$APP not found: run DISTRIBUTION=1 scripts/build.sh first"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
DMG="build/MacExplorer-$VERSION.dmg"
mkdir -p "$WORK"

# --- Signing identity ---------------------------------------------------------------------------
KEYCHAIN_ARGS=()
[[ -n "${SIGNING_KEYCHAIN:-}" ]] && KEYCHAIN_ARGS=(--keychain "$SIGNING_KEYCHAIN")
IDENTITY=${SIGNING_IDENTITY:-}
if [[ -z "$IDENTITY" ]]; then
  IDENTITIES=("${(@f)$(security find-identity -v -p codesigning ${SIGNING_KEYCHAIN:+"$SIGNING_KEYCHAIN"} 2>/dev/null |
    /usr/bin/grep -a '"Developer ID Application:' | awk '{print $2}' || true)}")
  IDENTITIES=(${IDENTITIES:#})
  (( ${#IDENTITIES} == 1 )) ||
    fail "Found ${#IDENTITIES} Developer ID Application identities; set SIGNING_IDENTITY (security find-identity -v -p codesigning)"
  IDENTITY=${IDENTITIES[1]}
fi

# --- Notary credentials -------------------------------------------------------------------------
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${NOTARY_KEY_PATH:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]]; then
  [[ -f "$NOTARY_KEY_PATH" ]] || fail "NOTARY_KEY_PATH $NOTARY_KEY_PATH does not exist"
  NOTARY_ARGS=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
else
  fail "No notary credentials: set NOTARY_PROFILE, or NOTARY_KEY_PATH, NOTARY_KEY_ID and NOTARY_ISSUER_ID"
fi

# Submits a file to Apple's notary service and waits; stops unless Apple accepts it.
notarize() {
  local FILE=$1 NAME=${1:t}
  local RESULT="$WORK/notary-$NAME.json"
  echo "  submitting $NAME (usually a few minutes)"
  xcrun notarytool submit "$FILE" "${NOTARY_ARGS[@]}" --wait --timeout 2h --output-format json \
    > "$RESULT" 2> "$WORK/notary-$NAME.err" || true
  local STATUS ID
  STATUS=$(plutil -extract status raw -o - "$RESULT" 2>/dev/null || echo "no answer")
  ID=$(plutil -extract id raw -o - "$RESULT" 2>/dev/null || echo "")
  [[ -n "$ID" ]] && xcrun notarytool log "$ID" "${NOTARY_ARGS[@]}" "$WORK/notary-log-$NAME.json" >/dev/null 2>&1 || true
  if [[ "$STATUS" != "Accepted" ]]; then
    echo "✗ Notarization of $NAME: $STATUS (submission ${ID:-unknown})"
    [[ -s "$WORK/notary-$NAME.err" ]] && sed 's/^/    /' "$WORK/notary-$NAME.err"
    [[ -f "$WORK/notary-log-$NAME.json" ]] && cat "$WORK/notary-log-$NAME.json"
    exit 1
  fi
  echo "  accepted (submission $ID)"
}

# --- 1. Sign the app, inside out ----------------------------------------------------------------
step "Signing MacExplorer $VERSION"
SIGN=(codesign --force --timestamp --options runtime "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY")
# Nested code first, deepest first: frameworks, dylibs, XPC services, extensions, helper apps,
# bundles with an executable, and loose Mach-O executables next to the main one. The SwiftPM resource
# bundles hold no code and are sealed by the app's signature.
NESTED=()
while IFS= read -r -d '' ITEM; do
  case "$ITEM" in
    *.bundle) [[ -d "$ITEM/Contents/MacOS" ]] && NESTED+=("$ITEM") ;;
    *.dylib) [[ "$ITEM" == *.framework/* ]] || NESTED+=("$ITEM") ;;
    *) NESTED+=("$ITEM") ;;
  esac
done < <(find "$APP/Contents" -depth \( -name '*.framework' -o -name '*.dylib' -o -name '*.xpc' \
  -o -name '*.appex' -o -name '*.app' -o -name '*.bundle' \) -print0)
while IFS= read -r -d '' ITEM; do
  [[ "$ITEM" == "$APP/Contents/MacOS/MacExplorer" ]] && continue
  file -b "$ITEM" | /usr/bin/grep -a -q "Mach-O" && NESTED+=("$ITEM")
done < <(find "$APP/Contents" -type f -perm +111 ! -path '*.framework/*' ! -path '*.xpc/*' \
  ! -path '*.appex/*' ! -path '*/Contents/*.app/*' -print0)
for ITEM in "${NESTED[@]}"; do
  echo "  ${ITEM#$APP/}"
  "${SIGN[@]}" "$ITEM"
done
"${SIGN[@]}" --entitlements App/MacExplorer.entitlements "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
DETAILS=$(codesign -dvv "$APP" 2>&1)
[[ "$DETAILS" == *"Authority=Developer ID Application:"* ]] || fail "The app is not signed with a Developer ID"
[[ "$DETAILS" == *"runtime"* ]] || fail "The signature has no hardened runtime"
[[ "$DETAILS" == *"Timestamp="* ]] || fail "The signature has no secure timestamp"
echo "$DETAILS" | /usr/bin/grep -a -E '^(Authority=Developer ID Application|TeamIdentifier)' | sed 's/^/  /'

# --- 2. Notarize and staple the app -------------------------------------------------------------
step "Notarizing the app"
ZIP="$WORK/MacExplorer-$VERSION.zip"
rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP"
notarize "$ZIP"
xcrun stapler staple "$APP"
rm -f "$ZIP"

# --- 3. Disk image: build, sign, notarize, staple -----------------------------------------------
step "Building the disk image"
# The Finder layout step needs Apple Events (a GUI session that may ask for permission): only
# locally, where the maintainer can answer. CI builds the image without the arranged window.
SKIP_BUILD=1 DMG_LAYOUT=${DMG_LAYOUT:-$([[ -n "${CI:-}" ]] && echo 0 || echo 1)} scripts/make-dmg.sh
codesign --force --timestamp "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY" "$DMG"
step "Notarizing the disk image"
notarize "$DMG"
xcrun stapler staple "$DMG"

# --- 4. Verify like Gatekeeper on a user's Mac --------------------------------------------------
step "Verifying"
xcrun stapler validate "$APP" >/dev/null || fail "The app has no valid notarization ticket"
xcrun stapler validate "$DMG" >/dev/null || fail "The disk image has no valid notarization ticket"
APP_ASSESSMENT=$(spctl --assess --type execute --verbose=4 "$APP" 2>&1) || fail "Gatekeeper rejects the app: $APP_ASSESSMENT"
[[ "$APP_ASSESSMENT" == *"Notarized Developer ID"* ]] || fail "The app is not assessed as notarized: $APP_ASSESSMENT"
DMG_ASSESSMENT=$(spctl --assess --type open --context context:primary-signature --verbose=4 "$DMG" 2>&1) ||
  fail "Gatekeeper rejects the disk image: $DMG_ASSESSMENT"
[[ "$DMG_ASSESSMENT" == *"Notarized Developer ID"* ]] || fail "The disk image is not assessed as notarized: $DMG_ASSESSMENT"
hdiutil verify -quiet "$DMG"
echo "  app: ${${(f)APP_ASSESSMENT}[2]:-$APP_ASSESSMENT}"
echo "  dmg: ${${(f)DMG_ASSESSMENT}[2]:-$DMG_ASSESSMENT}"

( cd build && shasum -a 256 "${DMG:t}" > "${DMG:t}.sha256" )
echo "✓ $DMG is signed, notarized and stapled"
echo "  SHA-256 $(cut -d' ' -f1 "$DMG.sha256")"
