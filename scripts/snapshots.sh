#!/bin/zsh
# Renders the main window for visual review (plan §9 "Snapshots", `make snapshots`).
#
#   scripts/snapshots.sh                 every location × layout × appearance × language
#   LOCATIONS="Documents home" LANGUAGES="de" scripts/snapshots.sh
#   LAYOUTS="details tiles" PAGES="" scripts/snapshots.sh      folder layouts only
#
# Each render starts build/Products.noindex/MacExplorer.app in its snapshot mode (`--snapshot <dir>`): one
# window on a temporary fixture home ("alex", neutral sample files and pictures, a tagged
# file, a favourite and recent items) with default settings, no discovery, no Spotlight and
# no access to the user's settings, session, history or pasteboard; the fixture home has the
# breadcrumb of a real home folder. The window is rendered into
# build/snapshots/<location>-<layout>-<appearance>-<language>.png and the app quits.
#
# LOCATIONS are folders of the fixture home, rendered in every layout of LAYOUTS. PAGES are
# the virtual locations, rendered in the layout their page or template chooses ("default";
# Home and the Gallery have their own pages). Build first (`make debug`, which
# `make snapshots` does).
set -euo pipefail
ROOT=${0:A:h:h}
APP="$ROOT/build/Products.noindex/MacExplorer.app/Contents/MacOS/MacExplorer"
OUT="$ROOT/build/snapshots"
LOCATIONS=(${=LOCATIONS:-Documents Downloads Pictures})
LAYOUTS=(${=LAYOUTS:-details largeIcons list tiles content})
PAGES=(${=PAGES-home thismac gallery network trash libraries alltags})
APPEARANCES=(${=APPEARANCES:-light dark})
LANGUAGES=(${=LANGUAGES:-en de})

[[ -x "$APP" ]] || { echo "✗ $APP is missing: run make debug first"; exit 1; }
mkdir -p "$OUT"
# A build with code coverage would otherwise leave default.profraw in the current directory.
export LLVM_PROFILE_FILE=/dev/null
STATUS=0
COUNT=0

# render NAME LOCATION [LAYOUT]
render() {
  local NAME=$1 LOCATION=$2 LAYOUT=${3:-}
  local ARGS=(--snapshot "$OUT" --snapshot-location "$LOCATION" --snapshot-appearance "$APPEARANCE" --snapshot-name "$NAME"
              -MacExplorerLanguage "$LANGUAGE" -AppleLanguages "($LANGUAGE)" -ApplePersistenceIgnoreState YES)
  [[ -n "$LAYOUT" ]] && ARGS+=(--snapshot-layout "$LAYOUT")
  if "$APP" "${ARGS[@]}" > "$OUT/$NAME.log" 2>&1; then
    COUNT=$((COUNT + 1))
    rm -f "$OUT/$NAME.log"
  else
    echo "✗ $NAME failed (log: build/snapshots/$NAME.log)"
    STATUS=1
  fi
}

for LANGUAGE in $LANGUAGES; do
  for APPEARANCE in $APPEARANCES; do
    for LOCATION in $LOCATIONS; do
      for LAYOUT in $LAYOUTS; do
        render "${LOCATION}-${LAYOUT}-${APPEARANCE}-${LANGUAGE}" "$LOCATION" "$LAYOUT"
      done
    done
    for PAGE in $PAGES; do
      render "${PAGE}-default-${APPEARANCE}-${LANGUAGE}" "$PAGE"
    done
  done
done
echo "✓ $COUNT snapshots in build/snapshots"
exit $STATUS
