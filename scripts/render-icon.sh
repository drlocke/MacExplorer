#!/bin/bash
# Checks and previews the app icon.
#   scripts/render-icon.sh [output-directory]        (default: build/icon)
#
# The icon is the Icon Composer document App/Resources/AppIcon.icon (icon.json plus one SVG per
# layer); edit it with Icon Composer (Xcode ▸ Open Developer Tool ▸ Icon Composer). Xcode compiles
# it with actool into Assets.car (Liquid Glass light, dark, tinted and clear appearances) and
# a small AppIcon.icns fallback (up to 256 px; the DMG volume icon is exported from the built app
# with scripts/export-app-icon.swift instead).
#
# This script
#   1. compiles the document with actool and fails on any warning,
#   2. renders all six appearances at 1024 px and the Default appearance at the small sizes with
#      ictool into the output directory,
#   3. refreshes docs/images/app-icon.png from build/Products.noindex/MacExplorer.app (the icon as the system draws
#      it, with the icon grid margin, sRGB) when a build exists.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
ICON="$ROOT/App/Resources/AppIcon.icon"
OUT="${1:-$ROOT/build/icon}"
DEVELOPER_DIR="$(xcode-select -p)"
ICTOOL="$DEVELOPER_DIR/../Applications/Icon Composer.app/Contents/Executables/ictool"

[[ -d "$ICON" ]] || { echo "error: $ICON not found" >&2; exit 1; }
rm -rf "$OUT"
mkdir -p "$OUT/compiled" "$OUT/renders"

echo "▸ Compiling AppIcon.icon with actool"
xcrun actool "$ICON" --compile "$OUT/compiled" --platform macosx --minimum-deployment-target 26.0 \
  --app-icon AppIcon --output-partial-info-plist "$OUT/compiled/partial.plist" \
  --warnings --notices --errors --output-format human-readable-text >"$OUT/compiled/actool.log" 2>&1 || {
  cat "$OUT/compiled/actool.log" >&2
  exit 1
}
if /usr/bin/grep -a -q -E "warning:|error:|notice:" "$OUT/compiled/actool.log"; then
  cat "$OUT/compiled/actool.log" >&2
  echo "error: actool reported problems for AppIcon.icon" >&2
  exit 1
fi
[[ -f "$OUT/compiled/Assets.car" && -f "$OUT/compiled/AppIcon.icns" ]] || {
  echo "error: actool did not produce Assets.car and AppIcon.icns" >&2
  exit 1
}

if [[ -x "$ICTOOL" ]]; then
  echo "▸ Rendering previews with ictool"
  for rendition in Default Dark TintedLight TintedDark ClearLight ClearDark; do
    "$ICTOOL" "$ICON" --export-image --output-file "$OUT/renders/$rendition-1024.png" --platform macOS \
      --rendition "$rendition" --width 1024 --height 1024 --scale 1 >/dev/null
  done
  for pixels in 512 256 128 64 32 16; do
    "$ICTOOL" "$ICON" --export-image --output-file "$OUT/renders/Default-$pixels.png" --platform macOS \
      --rendition Default --width "$pixels" --height "$pixels" --scale 1 >/dev/null
  done
else
  echo "note: ictool not found at $ICTOOL; skipping the preview renders"
fi

APP="$ROOT/build/Products.noindex/MacExplorer.app"
if [[ -d "$APP" ]]; then
  echo "▸ Updating docs/images/app-icon.png from build/Products.noindex/MacExplorer.app"
  mkdir -p "$ROOT/docs/images"
  swift "$ROOT/scripts/export-app-icon.swift" "$APP" "$ROOT/docs/images/app-icon.png" 512
else
  echo "note: build/Products.noindex/MacExplorer.app not found; run make debug to refresh docs/images/app-icon.png"
fi

echo "✓ Icon compiled cleanly; previews in ${OUT#"$ROOT/"}"
