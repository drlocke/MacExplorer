#!/bin/zsh
# Builds MacExplorer.app into build/Products.noindex/MacExplorer.app.
#   scripts/build.sh                 Release (universal arm64 + x86_64)
#   CONFIG=Debug scripts/build.sh    Debug (arm64)
#   DISTRIBUTION=1 scripts/build.sh  Release for publishing: compiles out the test-only launch
#                                    arguments and the snapshot mode (`#if DISTRIBUTION`)
# A Release build first runs the localization release gate (OPS-G041): it stops while a
# Windows-verbatim term of Localization/Glossary.json is unverified or a catalog check fails.
set -euo pipefail
ROOT=${0:A:h:h}
CONFIG=${CONFIG:-Release}
DISTRIBUTION=${DISTRIBUTION:-0}
CONDITIONS=()
if [[ "$DISTRIBUTION" == 1 ]]; then
  [[ "$CONFIG" == "Release" ]] || { echo "✗ DISTRIBUTION=1 needs CONFIG=Release"; exit 1; }
  CONDITIONS=('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) DISTRIBUTION')
fi
cd "$ROOT"
mkdir -p build

if [[ "$CONFIG" == "Release" ]]; then
  echo "▸ Localization release gate"
  swift scripts/l10n-check.swift --release "$ROOT" || {
    echo "✗ Release build stopped by the localization release gate (OPS-G041, scripts/l10n-check.swift --release)"
    exit 1
  }
fi

command -v xcodegen >/dev/null || { echo "✗ XcodeGen is missing: brew install xcodegen"; exit 1; }
xcodegen generate --quiet

# A stable signing identity keeps privacy permissions (Full Disk Access, Desktop, Documents,
# Downloads, Local Network) across rebuilds. See scripts/create-signing-identity.sh.
IDENTITY="-"
if security find-identity -p codesigning 2>/dev/null | /usr/bin/grep -q "MacExplorer Local Signing"; then
  IDENTITY="MacExplorer Local Signing"
fi

if [[ "$CONFIG" == "Release" ]]; then
  DESTINATION='generic/platform=macOS'
else
  DESTINATION='platform=macOS,arch=arm64'
fi
echo "▸ Building MacExplorer ($CONFIG, signing: $IDENTITY)"
scripts/dev/refresh-resource-bundles.sh build/DerivedData.noindex

set +e
xcodebuild -project MacExplorer.xcodeproj -scheme MacExplorer -configuration "$CONFIG" \
  -destination "$DESTINATION" -derivedDataPath build/DerivedData.noindex \
  -skipMacroValidation -skipPackagePluginValidation \
  CODE_SIGN_IDENTITY="-" "${CONDITIONS[@]}" \
  build > build/xcodebuild.log 2>&1
STATUS=$?
set -e
"$ROOT/scripts/xcfilter.sh" 80 < build/xcodebuild.log
if [[ $STATUS -ne 0 ]]; then
  echo "✗ Build failed (full log: build/xcodebuild.log)"
  exit $STATUS
fi

# Products.noindex: Spotlight skips folders named *.noindex, so no build copy shows up next to the
# installed app in Spotlight.
mkdir -p build/Products.noindex
rm -rf build/Products.noindex/MacExplorer.app
cp -R "build/DerivedData.noindex/Build/Products/$CONFIG/MacExplorer.app" build/Products.noindex/MacExplorer.app

# Re-sign only the final app: passing the identity to xcodebuild would also apply it to the
# package targets, which then demand a development team.
if [[ "$CONFIG" == "Release" ]]; then
  codesign --force --deep --options runtime --timestamp=none \
    --entitlements App/MacExplorer.entitlements --sign "$IDENTITY" build/Products.noindex/MacExplorer.app
elif [[ "$IDENTITY" != "-" ]]; then
  codesign --force --deep --timestamp=none --sign "$IDENTITY" build/Products.noindex/MacExplorer.app
fi
codesign --verify --deep --strict build/Products.noindex/MacExplorer.app

# Only build/Products.noindex/MacExplorer.app (or the installed copy) should handle folders and URLs, not the
# DerivedData copy.
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -u "build/DerivedData.noindex/Build/Products/$CONFIG/MacExplorer.app" 2>/dev/null || true
echo "✓ build/Products.noindex/MacExplorer.app ($(du -sh build/Products.noindex/MacExplorer.app | cut -f1))"
