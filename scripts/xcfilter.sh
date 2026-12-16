#!/bin/zsh
# Filters xcodebuild output down to errors, warnings from our own sources, failing tests and
# the result lines. Usage: scripts/xcfilter.sh [max-lines] < build.log
# Note: /usr/bin/grep is called explicitly because interactive shells may alias grep to ugrep.
/usr/bin/grep -a -E "(error:|warning:|\*\* (BUILD|TEST) (SUCCEEDED|FAILED)|Test Case .* failed|✘|Test run with|Executed [1-9][0-9]* test)" \
  | /usr/bin/grep -a -v "/SourcePackages/checkouts/" \
  | /usr/bin/grep -a -v "\[Connection\]" \
  | /usr/bin/grep -a -v "appintentsmetadataprocessor" \
  | /usr/bin/grep -a -v -E "CoreData: (error|warning)|contactsd|AddressBook|No sandbox extension entry" \
  | /usr/bin/grep -a -E -v "^ *(clang|builtin-|/Applications)" \
  | sort -u | head -${1:-80}
