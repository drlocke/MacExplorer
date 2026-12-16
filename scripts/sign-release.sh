#!/bin/zsh
# Signs build/Products.noindex/MacExplorer.app, packs it into build/MacExplorer-<version>.dmg and
# signs the disk image. Two modes, chosen by the credentials in the environment:
#
#   notarized    a Developer ID identity plus notary credentials: the app and the disk image are
#                notarized and stapled, and users open them without any Gatekeeper prompt.
#   self-signed  no notary credentials: signed with the project's own certificate ("MacExplorer
#                Release Signing", scripts/create-release-certificate.sh), not notarized. macOS asks
#                users to confirm the first launch (Open Anyway), but every release keeps the same
#                code-signing requirement, so privacy permissions survive updates.
#
#   DISTRIBUTION=1 scripts/build.sh && scripts/sign-release.sh     (or: make signed-dmg)
#
# The release workflow (.github/workflows/release.yml) runs it for every tag vX.Y.Z. Credentials
# never live in the repository; they come from the environment:
#
#   SIGNING_IDENTITY   optional: the identity name or its SHA-1 hash; default: the only
#                      "Developer ID Application" identity, else "MacExplorer Release Signing"
#   SIGNING_KEYCHAIN   optional: the keychain that holds it (CI uses a temporary keychain)
#   Notarization (optional; requires a Developer ID), either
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
RELEASE_CERTIFICATE="MacExplorer Release Signing"
# Prints the SHA-1 hashes of the code-signing identities whose name contains $1. Without -v,
# because macOS does not trust a self-signed certificate and -v lists only trusted ones.
identities() {
  security find-identity -p codesigning ${SIGNING_KEYCHAIN:+"$SIGNING_KEYCHAIN"} 2>/dev/null |
    /usr/bin/grep -a -F "\"$1" | awk '/^ *[0-9]+\)/ {print $2}' | sort -u || true
}
IDENTITY=${SIGNING_IDENTITY:-}
if [[ -z "$IDENTITY" ]]; then
  IDENTITIES=("${(@f)$(identities "Developer ID Application:")}")
  IDENTITIES=(${IDENTITIES:#})
  (( ${#IDENTITIES} == 0 )) && { IDENTITIES=("${(@f)$(identities "$RELEASE_CERTIFICATE\"")}"); IDENTITIES=(${IDENTITIES:#}); }
  (( ${#IDENTITIES} == 1 )) ||
    fail "Found ${#IDENTITIES} signing identities (Developer ID Application, else \"$RELEASE_CERTIFICATE\"); set SIGNING_IDENTITY (security find-identity -p codesigning)"
  IDENTITY=${IDENTITIES[1]}
fi

# --- Notary credentials -------------------------------------------------------------------------
if [[ -n "${NOTARY_PROFILE:-}" ]]; then
  NOTARY_ARGS=(--keychain-profile "$NOTARY_PROFILE")
elif [[ -n "${NOTARY_KEY_PATH:-}" && -n "${NOTARY_KEY_ID:-}" && -n "${NOTARY_ISSUER_ID:-}" ]]; then
  [[ -f "$NOTARY_KEY_PATH" ]] || fail "NOTARY_KEY_PATH $NOTARY_KEY_PATH does not exist"
  NOTARY_ARGS=(--key "$NOTARY_KEY_PATH" --key-id "$NOTARY_KEY_ID" --issuer "$NOTARY_ISSUER_ID")
elif [[ -n "${NOTARY_KEY_PATH:-}${NOTARY_KEY_ID:-}${NOTARY_ISSUER_ID:-}" ]]; then
  fail "Incomplete notary credentials: set all of NOTARY_KEY_PATH, NOTARY_KEY_ID and NOTARY_ISSUER_ID"
else
  NOTARY_ARGS=()
fi
NOTARIZE=$(( ${#NOTARY_ARGS} > 0 ))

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
if (( NOTARIZE )); then
  step "Signing MacExplorer $VERSION for notarization"
  # Apple's timestamp service; notarization requires a secure timestamp.
  TIMESTAMP=(--timestamp)
else
  step "Signing MacExplorer $VERSION (self-signed, not notarized)"
  TIMESTAMP=(--timestamp=none)
fi
SIGN=(codesign --force "${TIMESTAMP[@]}" --options runtime "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY")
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
[[ "$DETAILS" == *"runtime"* ]] || fail "The signature has no hardened runtime"
[[ "$DETAILS" == *"Authority="* ]] || fail "The app is signed ad hoc; releases need a certificate"
if (( NOTARIZE )); then
  [[ "$DETAILS" == *"Authority=Developer ID Application:"* ]] || fail "Notarization needs a Developer ID signature"
  [[ "$DETAILS" == *"Timestamp="* ]] || fail "The signature has no secure timestamp"
else
  # Users' privacy permissions are bound to this requirement: it must name the certificate, not
  # the code hash, or every update would ask for them again.
  REQUIREMENT=$(codesign -d -r- "$APP" 2>&1)
  [[ "$REQUIREMENT" == *"certificate leaf"* ]] || fail "The designated requirement is not bound to the certificate: $REQUIREMENT"
fi
echo "$DETAILS" | /usr/bin/grep -a -E '^(Authority=|TeamIdentifier)' | head -n 2 | sed 's/^/  /'

# --- 2. Notarize and staple the app -------------------------------------------------------------
if (( NOTARIZE )); then
  step "Notarizing the app"
  ZIP="$WORK/MacExplorer-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --keepParent "$APP" "$ZIP"
  notarize "$ZIP"
  xcrun stapler staple "$APP"
  rm -f "$ZIP"
fi

# --- 3. Disk image: build, sign, notarize, staple -----------------------------------------------
step "Building the disk image"
# The Finder layout step needs Apple Events (a GUI session that may ask for permission): only
# locally, where the maintainer can answer. CI builds the image without the arranged window.
SKIP_BUILD=1 DMG_LAYOUT=${DMG_LAYOUT:-$([[ -n "${CI:-}" ]] && echo 0 || echo 1)} scripts/make-dmg.sh
codesign --force "${TIMESTAMP[@]}" "${KEYCHAIN_ARGS[@]}" --sign "$IDENTITY" "$DMG"
if (( NOTARIZE )); then
  step "Notarizing the disk image"
  notarize "$DMG"
  xcrun stapler staple "$DMG"
fi

# --- 4. Verify like Gatekeeper on a user's Mac --------------------------------------------------
step "Verifying"
if (( ! NOTARIZE )); then
  codesign --verify --strict "$DMG" || fail "The disk image signature is invalid"
  hdiutil verify -quiet "$DMG"
  ( cd build && shasum -a 256 "${DMG:t}" > "${DMG:t}.sha256" )
  echo "✓ $DMG is signed with \"$(echo "$DETAILS" | sed -n 's/^Authority=//p' | head -n 1)\" (not notarized)"
  echo "  SHA-256 $(cut -d' ' -f1 "$DMG.sha256")"
  exit 0
fi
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
