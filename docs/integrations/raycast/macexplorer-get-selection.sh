#!/bin/zsh

# Raycast Script Command: copies the paths of the items selected in MacExplorer.
# In Raycast ▸ Settings ▸ Extensions, click + and choose Add Script Directory to add this folder.
# The first run asks for permission in System Settings ▸ Privacy & Security ▸ Automation.

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title MacExplorer: Get Selection
# @raycast.mode silent

# Optional parameters:
# @raycast.packageName MacExplorer

# Documentation:
# @raycast.description Copies the paths of the items selected in the front MacExplorer window, one per line.

if ! pgrep -xq MacExplorer; then
  echo "MacExplorer isn't running"
  exit 1
fi

paths=$(osascript <<'APPLESCRIPT'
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
) || { echo "MacExplorer didn't answer"; exit 1; }

if [[ -z "$paths" ]]; then
  echo "Nothing is selected in MacExplorer"
  exit 0
fi

printf '%s' "$paths" | pbcopy
count=$(printf '%s\n' "$paths" | wc -l | tr -d ' ')
if (( count == 1 )); then
  echo "Copied 1 path"
else
  echo "Copied $count paths"
fi
