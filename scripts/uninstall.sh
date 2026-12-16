#!/bin/zsh
# Removes MacExplorer from $PREFIX (default /Applications) and ~/Applications (MAC-G076).
#   scripts/uninstall.sh           resets the integration, then removes the app
#   PURGE=1 scripts/uninstall.sh   also removes settings, data, caches, logs and temporary files
#   scripts/uninstall.sh --cli-only   only removes the mxopen command (make uninstall-cli)
#
# The mxopen command ($CLI_PREFIX/mxopen, default /usr/local/bin, installed by make install-cli) is
# removed too, but only when its header shows that it is MacExplorer's script: another program of that
# name stays. Without write access to the folder the script prints the sudo command instead.
#
# Before a copy is deleted, its own headless reset runs:
#   MacExplorer.app/Contents/MacOS/MacExplorer --reset-integration [--purge]
# It restores Finder as the folder handler, removes an NSFileViewer that names MacExplorer,
# unregisters the login item and the privileged helper, unregisters the copy from Launch Services
# and resets its privacy grants (with --purge it also removes the user's data). A missing or broken
# app does not stop the uninstall: the script then only warns, because it never changes these
# system defaults itself.
set -euo pipefail
LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
BUNDLE_ID=de.macexplorer.MacExplorer
PURGE=${PURGE:-0}
RESET_TIMEOUT=${RESET_TIMEOUT:-180}
CLI_PREFIX=${CLI_PREFIX:-/usr/local/bin}

# Removes $CLI_PREFIX/mxopen when it is MacExplorer's script (App/CommandLine/mxopen), never another
# program of that name.
remove_cli() {
  local CLI="$CLI_PREFIX/mxopen"
  if [[ ! -e "$CLI" && ! -L "$CLI" ]]; then
    echo "No mxopen command in $CLI_PREFIX."
    return 0
  fi
  if ! head -n 3 "$CLI" 2>/dev/null | /usr/bin/grep -a -q '^# mxopen — opens folders and files in MacExplorer' ||
     ! /usr/bin/grep -a -q '^readonly BUNDLE_ID=de\.macexplorer\.MacExplorer$' "$CLI" 2>/dev/null; then
    echo "⚠︎ $CLI is not MacExplorer's mxopen; it is left alone."
    return 0
  fi
  if rm -f "$CLI" 2>/dev/null; then
    echo "✓ Removed $CLI"
  else
    echo "⚠︎ No permission to remove $CLI: run sudo rm \"$CLI\""
  fi
  return 0
}

if [[ "${1:-}" == "--cli-only" ]]; then
  remove_cli
  exit 0
fi

if pgrep -x MacExplorer >/dev/null; then
  osascript -e "tell application id \"$BUNDLE_ID\" to quit" 2>/dev/null || pkill -x MacExplorer || true
  for ATTEMPT in {1..20}; do pgrep -x MacExplorer >/dev/null || break; sleep 0.5; done
  pgrep -x MacExplorer >/dev/null && { pkill -x MacExplorer || true; }
fi

# Runs the headless reset of one installed copy; never fails the script.
reset_integration() {
  local app=$1
  local binary="$app/Contents/MacOS/MacExplorer"
  local -a arguments=(--reset-integration)
  [[ "$PURGE" == "1" ]] && arguments+=(--purge)
  if [[ ! -x "$binary" ]]; then
    echo "⚠︎ $binary is missing or not executable; Finder, NSFileViewer, the login item and the helper were not reset."
    echo "  Reinstall MacExplorer and uninstall again to reset them."
    return 0
  fi
  echo "▸ Resetting the integration of $app"
  # PURGE in the environment would also make the app purge; the switch decides instead.
  env PURGE=0 "$binary" "${arguments[@]}" &
  local pid=$! waited=0 resetStatus=0
  while kill -0 $pid 2>/dev/null && (( waited < RESET_TIMEOUT )); do
    sleep 1
    (( waited += 1 ))
  done
  if kill -0 $pid 2>/dev/null; then
    kill $pid 2>/dev/null || true
    echo "⚠︎ The integration reset did not finish within $RESET_TIMEOUT s and was stopped."
  fi
  wait $pid 2>/dev/null || resetStatus=$?
  if (( resetStatus != 0 )); then
    echo "⚠︎ The integration reset reported a problem (exit status $resetStatus); the uninstall continues."
  fi
  return 0
}

FOUND=0
for DIR in ${PREFIX:-/Applications} ~/Applications; do
  APP="$DIR/MacExplorer.app"
  [[ -d "$APP" ]] || continue
  FOUND=1
  reset_integration "$APP"
  "$LSREGISTER" -u "$APP" 2>/dev/null || true
  rm -rf "$APP"
  echo "✓ Removed $APP"
done
(( FOUND )) || echo "No installed MacExplorer.app in ${PREFIX:-/Applications} or ~/Applications."
remove_cli

if [[ "$PURGE" == "1" ]]; then
  # The app's --purge removes the same locations; this also covers a missing or broken app.
  TEMPORARY=$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null || true)
  TEMPORARY=${TEMPORARY:-${TMPDIR:-/tmp/}}
  defaults delete "$BUNDLE_ID" 2>/dev/null || true
  rm -rf ~/Library/Application\ Support/MacExplorer \
    ~/Library/Caches/$BUNDLE_ID \
    ~/Library/Saved\ Application\ State/$BUNDLE_ID.savedState \
    ~/Library/HTTPStorages/$BUNDLE_ID \
    ~/Library/HTTPStorages/$BUNDLE_ID.binarycookies \
    ~/Library/WebKit/$BUNDLE_ID \
    ~/Library/Logs/MacExplorer
  # Temporary folders: Quick Look and preview copies (MacExplorer/QuickLook, MacExplorer/Preview)
  # and the other working folders under MacExplorer/, mail attachments and template staging.
  rm -rf "${TEMPORARY%/}/MacExplorer" "${TEMPORARY%/}/MacExplorer Mail Attachments"
  find "${TEMPORARY%/}" -maxdepth 1 -name 'de.macexplorer.templates-*' -exec rm -rf {} + 2>/dev/null || true
  echo "✓ Removed settings, data, caches, logs and temporary files"
fi
