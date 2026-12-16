#!/bin/zsh

# Raycast Script Command: searches in MacExplorer.
# In Raycast ▸ Settings ▸ Extensions, click + and choose Add Script Directory to add this folder.

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Search in MacExplorer
# @raycast.mode silent

# Optional parameters:
# @raycast.packageName MacExplorer
# @raycast.argument1 { "type": "text", "placeholder": "Search for" }

# Documentation:
# @raycast.description Searches your home folder and its subfolders in MacExplorer. The query uses MacExplorer's search syntax (for example kind:picture beach).

# Where to search: an absolute folder path (default: your home folder, for example
# /Users/alex/Documents for a single folder), thisMac (This Mac), shared (connected network
# shares) or home (the Home page: everything Spotlight indexes on this Mac).
scope=$HOME

# Percent-encodes the UTF-8 bytes of a text; only A–Z a–z 0–9 - . _ ~ stay.
encode() {
  local byte out=""
  for byte in $(printf '%s' "$1" | LC_ALL=C od -An -v -tx1); do
    case $byte in
      2d|2e|5f|7e|3[0-9]|4[1-9a-f]|5[0-9a]|6[1-9a-f]|7[0-9a]) out+=$(printf "\\x$byte") ;;
      *) out+="%${(U)byte}" ;;
    esac
  done
  print -r -- "$out"
}

[[ -n "$1" ]] || { echo "Type something to search for"; exit 1; }
open "macexplorer://search?q=$(encode "$1")&scope=$(encode "$scope")"
echo "Searching in MacExplorer"
