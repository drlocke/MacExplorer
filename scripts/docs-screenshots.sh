#!/bin/zsh
# Renders the documentation screenshots into docs/images/ (README.md, docs/USER_GUIDE.md and
# docs/guide/ embed them). `make docs SCREENSHOTS=1` runs it before rendering the documentation.
#
#   scripts/docs-screenshots.sh                                     every screenshot of the list below
#   ONLY="home-light this-mac-dark" scripts/docs-screenshots.sh     some of them
#   OUT=build/docs-images scripts/docs-screenshots.sh               another output folder (for review)
#
# Each screenshot starts build/Products.noindex/MacExplorer.app in its snapshot mode (`--snapshot`, see
# scripts/snapshots.sh and App/Sources/Launch/LaunchArguments.swift): one window on a temporary
# fixture home ("alex", neutral sample files and pictures) with default settings and no access to
# your own files, settings, history or pasteboard. Build the app first (`make build` or
# `make debug`); this script never builds. Look at every image before committing it.
#
# The windows open on a Retina display (`--snapshot-scale 2`), so one has to be connected and awake.
set -euo pipefail
ROOT=${0:A:h:h}
APP="$ROOT/build/Products.noindex/MacExplorer.app/Contents/MacOS/MacExplorer"
OUT=${OUT:-$ROOT/docs/images}
[[ "$OUT" = /* ]] || OUT="$ROOT/$OUT"
WORK="$ROOT/build/docs-screenshots"
ONLY=(${=ONLY:-})
# The default content width of a snapshot window (pt, see LaunchArguments `--snapshot-width`).
DEFAULT_WIDTH=1180
# The height of the window chrome (tab bar, address bar, command bar) in points.
CHROME_HEIGHT=114

[[ -x "$APP" ]] || { echo "✗ $APP is missing: run make build (or make debug) first"; exit 1; }
mkdir -p "$OUT" "$WORK"
# A build with code coverage would otherwise leave default.profraw in the current directory.
export LLVM_PROFILE_FILE=/dev/null
STATUS=0
COUNT=0

wanted() { (( ${#ONLY} == 0 )) || (( ${ONLY[(Ie)$1]} )); }

# render NAME LANGUAGE APPEARANCE LOCATION [--snapshot-* options…] → $WORK/NAME.png
render() {
  local NAME=$1 LANGUAGE=$2 APPEARANCE=$3 LOCATION=$4
  shift 4
  rm -f "$WORK/$NAME".{png,json,log}
  if "$APP" --snapshot "$WORK" --snapshot-name "$NAME" --snapshot-location "$LOCATION" --snapshot-appearance "$APPEARANCE" --snapshot-scale 2 "$@" \
       -MacExplorerLanguage "$LANGUAGE" -AppleLanguages "($LANGUAGE)" -ApplePersistenceIgnoreState YES > "$WORK/$NAME.log" 2>&1 \
     && [[ -s "$WORK/$NAME.png" ]]; then
    rm -f "$WORK/$NAME.log"
    return 0
  fi
  echo "✗ $NAME failed (log: ${WORK#$ROOT/}/$NAME.log)"
  STATUS=1
  return 1
}

# shot NAME LANGUAGE APPEARANCE LOCATION [--snapshot-* options…]: a whole window.
shot() {
  wanted "$1" || return 0
  render "$@" || return 0
  cp "$WORK/$1.png" "$OUT/$1.png"
  COUNT=$((COUNT + 1))
}

# panel NAME WINDOW LANGUAGE APPEARANCE LOCATION [options…]: another window of a snapshot state.
panel() {
  wanted "$1" || return 0
  local NAME=$1 WINDOW=$2
  render "$NAME" "${@:3}" || return 0
  cp "$WORK/$NAME-$WINDOW.png" "$OUT/$NAME.png"
  COUNT=$((COUNT + 1))
}

# chrome NAME LANGUAGE APPEARANCE LOCATION [--snapshot-* options…]: only the top of the window
# (tabs, address bar and command bar).
chrome() {
  wanted "$1" || return 0
  local NAME=$1
  render "$NAME-window" "${@:2}" || return 0
  local WIDTH HEIGHT
  WIDTH=$(sips -g pixelWidth "$WORK/$NAME-window.png" | awk '/pixelWidth/ { print $2 }')
  HEIGHT=$(( CHROME_HEIGHT * WIDTH / DEFAULT_WIDTH ))
  # sips centres the crop when the offset is 0 0, so the crop starts one pixel row down.
  if sips -c "$HEIGHT" "$WIDTH" --cropOffset 1 0 "$WORK/$NAME-window.png" --out "$OUT/$NAME.png" > /dev/null; then
    COUNT=$((COUNT + 1))
  else
    echo "✗ $NAME: cropping failed"
    STATUS=1
  fi
}

# The main window: Details view of Documents with tabs, address bar, command bar, navigation
# pane and status bar.
shot   window-details-light      en light Documents --snapshot-layout details
shot   window-details-dark       en dark  Documents --snapshot-layout details
# The window chrome with a selected file (Cut, Copy, Rename, Share and Delete enabled).
chrome address-bar-light         en light Documents --snapshot-layout details --snapshot-select "Budget 2026.csv"
chrome address-bar-dark          en dark  Documents --snapshot-layout details --snapshot-select "Budget 2026.csv"
# The preview pane: a picture in Large icons, and a Markdown file in Details (wider window, so
# that the Size column stays visible next to the pane).
shot   preview-picture-light     en light Pictures  --snapshot-layout largeIcons --snapshot-pane preview --snapshot-select "Beach.png"
shot   preview-picture-dark      en dark  Pictures  --snapshot-layout largeIcons --snapshot-pane preview --snapshot-select "Beach.png"
shot   preview-text-light        en light Documents --snapshot-layout details --snapshot-pane preview --snapshot-select "Meeting notes.md" --snapshot-width 1400
# The details pane with a selected file (wider window, like the Markdown preview).
shot   details-pane-light        en light Documents --snapshot-layout details --snapshot-pane details --snapshot-select "Budget 2026.csv" --snapshot-width 1400
# Find Command or Folder… with a typed text and a selected file.
shot   command-finder-light      en light Documents --snapshot-layout details --snapshot-select "Budget 2026.csv" --snapshot-state command-finder --snapshot-text "new"
shot   command-finder-dark       en dark  Documents --snapshot-layout details --snapshot-select "Budget 2026.csv" --snapshot-state command-finder --snapshot-text "new"
# Other layouts.
shot   layout-tiles-light        en light Documents --snapshot-layout tiles
shot   layout-content-light      en light Documents --snapshot-layout content
# The virtual locations.
shot   home-light                en light home
shot   home-dark                 en dark  home
shot   this-mac-light            en light thismac
shot   this-mac-dark             en dark  thismac
shot   gallery-light             en light gallery
# Two folders in one tab, and a saved set of tabs in the navigation pane (wider windows, so that the
# Type columns stay visible).
shot   two-folders-light         en light Downloads --snapshot-layout details --snapshot-state two-folders --snapshot-width 1320
shot   two-folders-dark          en dark  Downloads --snapshot-layout details --snapshot-state two-folders --snapshot-width 1320
shot   workspaces-light          en light Downloads --snapshot-layout details --snapshot-state workspaces --snapshot-width 1320
shot   workspaces-dark           en dark  Downloads --snapshot-layout details --snapshot-state workspaces --snapshot-width 1320
# The overview of all servers with their status.
shot   servers-light             en light Documents --snapshot-state servers
shot   servers-dark              en dark  Documents --snapshot-state servers
# Two versions of a folder, and of a text inside them.
shot   comparison-light          en light Documents --snapshot-state comparison
shot   comparison-dark           en dark  Documents --snapshot-state comparison
shot   comparison-text-light     en light Documents --snapshot-state comparison-text
shot   comparison-text-dark      en dark  Documents --snapshot-state comparison-text
# What uses the space in the home folder.
shot   disk-space-light          en light "~" --snapshot-state disk-space
shot   disk-space-dark           en dark  "~" --snapshot-state disk-space
shot   duplicates-light          en light "~" --snapshot-state duplicates
# The Automatic Rules window: the editor with its preview.
panel  automatic-rules-light     rules_editor en light Downloads --snapshot-state automatic-rules
panel  automatic-rules-dark      rules_editor en dark  Downloads --snapshot-state automatic-rules
# A German example (the UI follows the system language).
shot   window-details-light-de   de light Documents --snapshot-layout details
shot   home-light-de             de light home

echo "✓ $COUNT screenshots in ${OUT#$ROOT/}"
exit $STATUS
