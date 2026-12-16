# Alfred "Run Script" action: opens a folder in MacExplorer, or shows a file in its folder.
#
# Settings of the Run Script action:
#   Language: /bin/zsh
#   Input:    with input as argv
#   Script:   the lines below (paste them, or use "External Script" with this file)
#
# Connect it to a File Filter (keyword, for example "mx") or to a File Action.

target=${1:-$HOME}
target=${target/#\~/$HOME}

# Folders open in a MacExplorer tab; files are revealed (shown in their folder, selected).
open -b de.macexplorer.MacExplorer "$target"
