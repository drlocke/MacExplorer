#!/bin/zsh
# Renders the Homebrew cask (packaging/homebrew/macexplorer.rb) for one release.
#
#   scripts/homebrew-cask.sh <version> <sha256> [output]
#       fills in the version (x.y.z) and the SHA-256 of MacExplorer-<version>.dmg and writes the
#       cask to output (default: standard output). The release workflow pushes the result to the tap
#       as Casks/macexplorer.rb (docs/RELEASING.md).
set -euo pipefail

usage() { sed -n '2,8p' "$ZSH_ARGZERO" | sed 's/^# \{0,1\}//'; }

if [[ $# -lt 2 || $# -gt 3 ]]; then usage >&2; exit 2; fi
VERSION=$1
SHA256=$2
OUTPUT=${3:-}
TEMPLATE="${0:A:h}/../packaging/homebrew/macexplorer.rb"

[[ "$VERSION" =~ '^[0-9]+\.[0-9]+\.[0-9]+$' ]] || { echo "✗ Not a version x.y.z: $VERSION" >&2; exit 2; }
[[ "$SHA256" =~ '^[0-9a-f]{64}$' ]] || { echo "✗ Not a SHA-256 in lowercase hex: $SHA256" >&2; exit 2; }

RENDERED=$(sed -e "s/@VERSION@/$VERSION/" -e "s/@SHA256@/$SHA256/" "$TEMPLATE")
if [[ "$RENDERED" == *@VERSION@* || "$RENDERED" == *@SHA256@* ]]; then
  echo "✗ The template still has a placeholder" >&2
  exit 1
fi
if [[ -n "$OUTPUT" ]]; then
  print -r -- "$RENDERED" > "$OUTPUT"
  echo "✓ Wrote the cask for MacExplorer $VERSION to $OUTPUT"
else
  print -r -- "$RENDERED"
fi
