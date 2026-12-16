# MacExplorer shell functions for zsh.
#
# Load them from ~/.zshrc:
#   source /path/to/MacExplorer/docs/integrations/macexplorer.zsh
#
#   mx [path…]              open folders in MacExplorer (default: the current folder);
#                           files are shown in their folder, selected
#   cdx                     cd to the folder of the front MacExplorer window
#   mxsel                   print the paths of the items selected in MacExplorer, one per line
#   mxsearch <query> [dir]  search in MacExplorer (default: the current folder and its subfolders)
#
# mx works without mxopen; install mxopen with `make install-cli` for its extra options
# (--tab, --new-window, -R). cdx and mxsel use AppleScript: the first call asks for permission
# in System Settings ▸ Privacy & Security ▸ Automation.

typeset -g MACEXPLORER_BUNDLE_ID=de.macexplorer.MacExplorer

# Opens folders in MacExplorer; files are revealed (shown in their folder, selected).
mx() {
  if (( $# == 0 )); then
    open -b "$MACEXPLORER_BUNDLE_ID" .
  else
    open -b "$MACEXPLORER_BUNDLE_ID" "$@"
  fi
}

# Changes to the folder of the front MacExplorer window (the Desktop when none is open).
cdx() {
  pgrep -xq MacExplorer || { print -u2 "cdx: MacExplorer isn't running"; return 1; }
  local folder
  folder=$(osascript -e 'tell application id "de.macexplorer.MacExplorer" to get POSIX path of (insertion location as alias)') || return
  cd "$folder"
}

# Prints the POSIX paths of the selected items, one per line.
mxsel() {
  pgrep -xq MacExplorer || { print -u2 "mxsel: MacExplorer isn't running"; return 1; }
  osascript <<'APPLESCRIPT'
tell application id "de.macexplorer.MacExplorer"
	set theItems to selection as alias list
end tell
set thePaths to {}
repeat with anItem in theItems
	set end of thePaths to POSIX path of (contents of anItem)
end repeat
set AppleScript's text item delimiters to linefeed
return thePaths as text
APPLESCRIPT
}

# Searches in MacExplorer: mxsearch 'kind:picture beach' ~/Pictures
mxsearch() {
  (( $# >= 1 )) || { print -u2 "usage: mxsearch <query> [folder]"; return 64; }
  local folder=${2:-.}
  [[ -d "$folder" ]] || { print -u2 "mxsearch: $folder isn't a folder"; return 1; }
  open "macexplorer://search?q=$(_mx_encode "$1")&scope=$(_mx_encode "${folder:A}")"
}

# Percent-encodes the UTF-8 bytes of a text; only A–Z a–z 0–9 - . _ ~ stay (like mxopen).
_mx_encode() {
  local byte out=""
  for byte in $(printf '%s' "$1" | LC_ALL=C od -An -v -tx1); do
    case $byte in
      2d|2e|5f|7e|3[0-9]|4[1-9a-f]|5[0-9a]|6[1-9a-f]|7[0-9a]) out+=$(printf "\\x$byte") ;;
      *) out+="%${(U)byte}" ;;
    esac
  done
  print -r -- "$out"
}
