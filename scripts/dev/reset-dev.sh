#!/bin/zsh
# Cleans up a development Mac after many builds (`make reset-dev`).
#
#   scripts/dev/reset-dev.sh                  dry run: list the stale Launch Services records it would remove
#   scripts/dev/reset-dev.sh --apply          unregister them
#   scripts/dev/reset-dev.sh --apply --all    also unregister build/Products.noindex/MacExplorer.app itself
#   make reset-dev [APPLY=1]
#
# Launch Services: every build copy registers the bundle identifier de.macexplorer.MacExplorer, so old
# copies (build/DerivedData.noindex, build/dd.noindex/<package>, build/release/DerivedData.noindex,
# build/dmg-staging.noindex, build/workspaces.noindex/<name>) make the Dock, Finder and Open With show
# stale icons or open an outdated build. The script reads `lsregister -dump`, picks the MacExplorer.app
# records below this repository's build/ folder, keeps build/Products.noindex/MacExplorer.app while it
# exists (make run uses it; --all includes it) and unregisters the rest with `lsregister -u`. Installed
# copies (/Applications, ~/Applications) and every other app stay registered. (Spotlight never lists
# the build copies: they all live in *.noindex folders.)
set -euo pipefail
SCRIPT=${0:A}
ROOT=${0:A:h:h:h}
LSREGISTER=${LSREGISTER:-/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister}

# The header comment up to the first code line (inside a function $0 is the function's name).
usage() { awk 'NR > 1 && /^#/ { sub(/^# ?/, ""); print; next } NR > 1 { exit }' "$SCRIPT"; }

APPLY=0
ALL=0
for ARG in "$@"; do
  case "$ARG" in
    --apply) APPLY=1 ;;
    --all) ALL=1 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "✗ Unknown option $ARG (see scripts/dev/reset-dev.sh --help)"; exit 2 ;;
  esac
done

# 1. Launch Services ----------------------------------------------------------------------------------
BUILD_DIR="$ROOT/build"
MAIN_APP="$BUILD_DIR/Products.noindex/MacExplorer.app"
STALE=()
while IFS= read -r APP_PATH; do
  [[ "$APP_PATH" == "$BUILD_DIR/"*"/MacExplorer.app" ]] || continue
  if [[ "$APP_PATH" == "$MAIN_APP" && -d "$APP_PATH" ]] && (( ! ALL )); then continue; fi
  (( ${STALE[(Ie)$APP_PATH]} )) || STALE+=("$APP_PATH")
done < <("$LSREGISTER" -dump 2>/dev/null | /usr/bin/grep -a -E '^path:' | sed -E 's/^path:[[:space:]]+//; s/ \(0x[0-9a-fA-F]+\)$//')

if (( ${#STALE} == 0 )); then
  echo "✓ No stale Launch Services records of build copies below $BUILD_DIR"
else
  (( APPLY )) && echo "▸ Unregistering ${#STALE} build copies from Launch Services" || echo "▸ ${#STALE} stale Launch Services record(s) (dry run; --apply removes them):"
  for APP_PATH in "${STALE[@]}"; do
    STATE=""; [[ -d "$APP_PATH" ]] || STATE=" (no longer on disk)"
    if (( APPLY )); then
      if "$LSREGISTER" -u "$APP_PATH" 2>/dev/null; then echo "  ✓ ${APP_PATH#$ROOT/}$STATE"; else echo "  ⚠︎ ${APP_PATH#$ROOT/}$STATE: lsregister -u failed"; fi
    else
      echo "  ${APP_PATH#$ROOT/}$STATE"
    fi
  done
fi
for DIR in "$BUILD_DIR/dd.noindex" "$BUILD_DIR/DerivedData.noindex" "$BUILD_DIR/release/DerivedData.noindex" "$BUILD_DIR/workspaces.noindex"; do
  [[ -d "$DIR" ]] && echo "– ${DIR#$ROOT/} uses $(du -sh "$DIR" 2>/dev/null | cut -f1) (make clean removes build/)"
done

