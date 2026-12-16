#!/bin/zsh
# Installs build/Products.noindex/MacExplorer.app into $PREFIX (default /Applications, or ~/Applications when
# /Applications is not writable) and registers it with LaunchServices.
set -euo pipefail
ROOT=${0:A:h:h}
APP="$ROOT/build/Products.noindex/MacExplorer.app"
[[ -d "$APP" ]] || { echo "✗ $APP not found. Run make build first."; exit 1; }

PREFIX=${PREFIX:-/Applications}
if [[ ! -w "$PREFIX" ]]; then
  echo "⚠︎ $PREFIX is not writable, installing to ~/Applications instead"
  PREFIX=~/Applications
fi
mkdir -p "$PREFIX"
TARGET="$PREFIX/MacExplorer.app"

# Quit a running instance gracefully (gives it the chance to save its session).
if pgrep -x MacExplorer >/dev/null; then
  osascript -e 'tell application id "de.macexplorer.MacExplorer" to quit' 2>/dev/null || pkill -x MacExplorer || true
  for _ in {1..20}; do pgrep -x MacExplorer >/dev/null || break; sleep 0.25; done
fi

rm -rf "$TARGET"
ditto "$APP" "$TARGET"
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
"$LSREGISTER" -f "$TARGET" 2>/dev/null || true
# The installed copy is the one Finder, Open With and the folder handler use (make run registers the
# build copy again while it runs).
"$LSREGISTER" -u "$APP" 2>/dev/null || true
echo "✓ Installed $TARGET"
