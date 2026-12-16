#!/bin/zsh
# Builds the documentation (`make docs`):
#   1. regenerates the generated parts of docs/KEYBOARD_SHORTCUTS.md (from the key binding presets,
#      menu layout and command catalog in ExplorerCore) and docs/FEATURES.md (from the feature
#      specification in docs/plan/features/ and the command catalog), and the area pages in
#      docs/features/; the hand-written text above the "BEGIN GENERATED CONTENT" marker of the two
#      documents is kept, the area pages are generated completely;
#   2. renders README.md, CHANGELOG.md and docs/**/*.md (not the internal specification in
#      docs/plan and docs/research) to standalone HTML in build/docs/ (open build/docs/index.html;
#      the style follows App/Help/style.css);
#   3. checks every relative link and #anchor, also those of the specification, and fails on
#      broken ones, on links from a rendered page to a folder without a README.md and on images
#      without alternative text (A11Y-G141).
#
#   scripts/render-docs.sh                  all of the above
#   scripts/render-docs.sh --check          change nothing in docs/: fail when a generated document is
#                                           out of date, then check the links (for CI)
#   scripts/render-docs.sh --screenshots    first re-render docs/images/ with scripts/docs-screenshots.sh
#                                           (needs build/Products.noindex/MacExplorer.app; also SCREENSHOTS=1 make docs)
#
# The tools live in scripts/docs/DocsExport (a Swift package that depends on ExplorerCore). They
# are built with xcodebuild, because `swift build` does not compile String Catalogs and the
# command titles would be their keys.
set -euo pipefail
ROOT=${0:A:h:h}
cd "$ROOT"
CHECK=""
SHOTS=${SCREENSHOTS:-}
for ARG in "$@"; do
  case "$ARG" in
    --check) CHECK="--check" ;;
    --screenshots) SHOTS=1 ;;
    -h|--help) sed -n '2,23p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "✗ Unknown option $ARG (see scripts/render-docs.sh --help)"; exit 2 ;;
  esac
done

TOOLS="$ROOT/scripts/docs/DocsExport"
DD="$ROOT/build/docs-tools/dd"
BIN="$DD/Build/Products/Debug"
LOG="$ROOT/build/docs-tools/build.log"
mkdir -p "$ROOT/build/docs-tools"

if [[ -n "$SHOTS" && "$SHOTS" != 0 ]]; then
  echo "▸ Rendering the documentation screenshots"
  scripts/docs-screenshots.sh
fi

echo "▸ Building the documentation tools"
"$ROOT/scripts/dev/refresh-resource-bundles.sh" "$DD"
if ! (cd "$TOOLS" && xcodebuild -scheme DocsExport-Package -destination 'platform=macOS' -configuration Debug \
        -derivedDataPath "$DD" -skipMacroValidation -skipPackagePluginValidation build > "$LOG" 2>&1); then
  "$ROOT/scripts/xcfilter.sh" 40 < "$LOG" || true
  echo "✗ Building the documentation tools failed (log: build/docs-tools/build.log)"
  exit 1
fi

echo "▸ Generating docs/KEYBOARD_SHORTCUTS.md, docs/FEATURES.md and docs/features/"
STATUS=0
"$BIN/docs-export" shortcuts docs/KEYBOARD_SHORTCUTS.md $CHECK || STATUS=1
"$BIN/docs-export" features docs/plan/features docs/FEATURES.md docs/features $CHECK || STATUS=1

echo "▸ Rendering HTML and checking links"
"$BIN/docs-site" "$ROOT" "$ROOT/build/docs" || STATUS=1

if [[ $STATUS -ne 0 ]]; then
  echo "✗ make docs failed"
  exit $STATUS
fi
echo "✓ Documentation ready: build/docs/index.html"
