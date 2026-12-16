#!/bin/zsh

# Raycast Script Command: opens a folder in MacExplorer, or shows a file in its folder.
# In Raycast ▸ Settings ▸ Extensions, click + and choose Add Script Directory to add this folder.

# Required parameters:
# @raycast.schemaVersion 1
# @raycast.title Open in MacExplorer
# @raycast.mode silent

# Optional parameters:
# @raycast.packageName MacExplorer
# @raycast.argument1 { "type": "text", "placeholder": "Folder (default: Home)", "optional": true }

# Documentation:
# @raycast.description Opens a folder in MacExplorer; a file is shown in its folder, selected.

target=${1:-$HOME}
target=${target/#\~/$HOME}

if [[ ! -e "$target" ]]; then
  echo "Not found: $target"
  exit 1
fi

# Folders open in a MacExplorer tab; files are revealed (shown in their folder, selected).
open -b de.macexplorer.MacExplorer "$target"
echo "Opened in MacExplorer"
