#!/bin/zsh
# Xcode's incremental build does not re-copy a package resource bundle into a test bundle or
# the app when the bundle's contents change (for example when a String Catalog gains its first
# language). Deleting the embedded copies forces a fresh copy on the next build.
#   scripts/dev/refresh-resource-bundles.sh <DerivedData path>
DD=${1:?DerivedData path}
[[ -d "$DD/Build/Products" ]] || exit 0
find "$DD/Build/Products" -maxdepth 6 -type d \( -path "*.xctest/Contents/Resources/*.bundle" -o -path "*.app/Contents/Resources/Explorer*_Explorer*.bundle" \) -prune -exec rm -rf {} + 2>/dev/null
exit 0
