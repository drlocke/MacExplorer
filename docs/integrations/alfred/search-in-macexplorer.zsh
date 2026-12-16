# Alfred "Run Script" action: searches in MacExplorer.
#
# Settings of the Run Script action:
#   Language: /bin/zsh
#   Input:    with input as argv
#   Script:   the lines below (paste them, or use "External Script" with this file)
#
# Connect it to a Keyword input (for example "mxs", "Argument Required").
# The query uses MacExplorer's search syntax, for example: kind:picture beach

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

[[ -n "$1" ]] || exit 0
open "macexplorer://search?q=$(encode "$1")&scope=$(encode "$scope")"
