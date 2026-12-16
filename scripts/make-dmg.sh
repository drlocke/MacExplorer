#!/bin/zsh
# Builds build/MacExplorer-<version>.dmg: open it and drag MacExplorer into Applications.
#   scripts/make-dmg.sh              builds the app first
#   SKIP_BUILD=1 scripts/make-dmg.sh uses the existing build/Products.noindex/MacExplorer.app
#   DMG_LAYOUT=0 scripts/make-dmg.sh skips the Finder window layout step (no Apple Events)
set -euo pipefail
ROOT=${0:A:h:h}
cd "$ROOT"
if [[ "${SKIP_BUILD:-0}" == "1" ]]; then
  # A DMG is a release artifact: the localization release gate (OPS-G041) also guards an existing
  # build (scripts/build.sh runs it for every Release build).
  swift scripts/l10n-check.swift --release "$ROOT" || {
    echo "✗ DMG stopped by the localization release gate (OPS-G041, scripts/l10n-check.swift --release)"
    exit 1
  }
else
  scripts/build.sh
fi

APP=build/Products.noindex/MacExplorer.app
[[ -d "$APP" ]] || { echo "✗ $APP not found"; exit 1; }
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
VOLUME="MacExplorer $VERSION"
DMG="build/MacExplorer-$VERSION.dmg"
STAGING=build/dmg-staging.noindex
RW=build/MacExplorer-rw.dmg

rm -rf "$STAGING" "$RW" "$DMG"
mkdir -p "$STAGING/.background"
ditto "$APP" "$STAGING/MacExplorer.app"
ln -s /Applications "$STAGING/Applications"
swift scripts/dmg-background.swift "$STAGING/.background/background.png" "$STAGING/.background/background@2x.png"
tiffutil -cathidpicheck "$STAGING/.background/background.png" "$STAGING/.background/background@2x.png" \
  -out "$STAGING/.background/background.tiff" >/dev/null 2>&1
rm -f "$STAGING/.background/background.png" "$STAGING/.background/background@2x.png"
# Volume icon = app icon, exported from the compiled Icon Composer icon in all sizes up to 1024 px
# (actool's AppIcon.icns fallback stops at 256 px); the fallback copy is used if the export fails.
if ! swift scripts/export-app-icon.swift "$APP" "$STAGING/.VolumeIcon.icns" 2>/dev/null; then
  [[ -f "$APP/Contents/Resources/AppIcon.icns" ]] && cp "$APP/Contents/Resources/AppIcon.icns" "$STAGING/.VolumeIcon.icns"
fi

# Detach a leftover volume from an earlier run.
[[ -d "/Volumes/$VOLUME" ]] && hdiutil detach "/Volumes/$VOLUME" -quiet -force || true

SIZE_MB=$(( $(du -sm "$STAGING" | cut -f1) + 40 ))
hdiutil create -quiet -srcfolder "$STAGING" -volname "$VOLUME" -fs HFS+ -format UDRW -size "${SIZE_MB}m" "$RW"
DEVICE=$(hdiutil attach -readwrite -noverify -noautoopen "$RW" | /usr/bin/grep -a -E '^/dev/' | head -1 | awk '{print $1}')
MOUNT="/Volumes/$VOLUME"
# Custom volume icon flag.
[[ -f "$MOUNT/.VolumeIcon.icns" ]] && SetFile -a C "$MOUNT" 2>/dev/null || true

# Window layout via Finder. Optional: without Apple Events permission the DMG still works,
# only without the arranged layout.
if [[ "${DMG_LAYOUT:-1}" == "1" ]]; then
  if ! osascript <<APPLESCRIPT 2>/dev/null
tell application "Finder"
  tell disk "$VOLUME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {200, 120, 860, 540}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 128
    set text size of viewOptions to 13
    set background picture of viewOptions to file ".background:background.tiff"
    set position of item "MacExplorer.app" of container window to {170, 210}
    set position of item "Applications" of container window to {490, 210}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
APPLESCRIPT
  then
    echo "⚠︎ Finder layout skipped (no Apple Events permission); the DMG works without it."
  fi
fi

sync
hdiutil detach "$DEVICE" -quiet || hdiutil detach "$DEVICE" -quiet -force
hdiutil convert -quiet "$RW" -format ULFO -o "$DMG"
rm -rf "$RW" "$STAGING"

if security find-identity -p codesigning 2>/dev/null | /usr/bin/grep -q "MacExplorer Local Signing"; then
  codesign --force --timestamp=none --sign "MacExplorer Local Signing" "$DMG"
fi
hdiutil verify -quiet "$DMG"
echo "✓ $DMG ($(du -h "$DMG" | cut -f1))"
