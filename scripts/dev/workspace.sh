#!/bin/zsh
# Private working copies for work packages that run in parallel inside the same package.
# Each copy has its own build/ folder, so builds of unfinished code never disturb each other.
#
#   scripts/dev/workspace.sh create NAME           fresh copy → prints its path
#   scripts/dev/workspace.sh diff NAME             files added/changed/deleted in the copy
#   scripts/dev/workspace.sh merge NAME PATH…      copies the copy's changes under PATHs back
#                                                  (String Catalogs are merged key by key)
#   scripts/dev/workspace.sh remove NAME
#
# Workspaces live in build/workspaces.noindex/<NAME> (with a pristine baseline in <NAME>.base).
set -euo pipefail
ROOT=${0:A:h:h:h}
WSROOT=${WORKSPACES:-$ROOT/build/workspaces.noindex}
COMMAND=${1:-}; NAME=${2:-}
[[ -n "$COMMAND" && -n "$NAME" ]] || { echo "usage: workspace.sh create|diff|merge|remove NAME [PATH…]"; exit 2; }
WS="$WSROOT/$NAME"; BASE="$WSROOT/$NAME.base"
EXCLUDES=(--exclude build/ --exclude .build/ --exclude '*.xcodeproj' --exclude .swiftpm/ --exclude .DS_Store)

changes() {
  # Prints "A path", "M path" or "D path" relative to the repository root.
  (cd "$WS" && find . -type f ! -path './build/*' ! -path '*/.build/*' ! -path '*.xcodeproj/*' ! -path '*/.swiftpm/*' ! -name .DS_Store | sed 's|^\./||' | sort) > "$WSROOT/$NAME.files.ws"
  (cd "$BASE" && find . -type f ! -name .DS_Store | sed 's|^\./||' | sort) > "$WSROOT/$NAME.files.base"
  comm -23 "$WSROOT/$NAME.files.ws" "$WSROOT/$NAME.files.base" | sed 's/^/A /'
  comm -13 "$WSROOT/$NAME.files.ws" "$WSROOT/$NAME.files.base" | sed 's/^/D /'
  comm -12 "$WSROOT/$NAME.files.ws" "$WSROOT/$NAME.files.base" | while read -r FILE; do
    cmp -s "$WS/$FILE" "$BASE/$FILE" || echo "M $FILE"
  done
}

case "$COMMAND" in
  create)
    rm -rf "$WS" "$BASE"
    mkdir -p "$WS" "$BASE"
    rsync -a "${EXCLUDES[@]}" "$ROOT/" "$WS/"
    rsync -a "${EXCLUDES[@]}" "$ROOT/" "$BASE/"
    echo "$WS"
    ;;
  diff)
    changes
    ;;
  merge)
    shift 2
    [[ $# -gt 0 ]] || { echo "merge needs at least one PATH prefix"; exit 2; }
    changes | while read -r KIND FILE; do
      INSIDE=0
      for PREFIX in "$@"; do [[ "$FILE" == "$PREFIX"* ]] && INSIDE=1; done
      if [[ $INSIDE -eq 0 ]]; then echo "skip (outside owned paths): $KIND $FILE"; continue; fi
      case "$KIND" in
        D) rm -f "$ROOT/$FILE"; echo "deleted $FILE" ;;
        A|M)
          if [[ "$FILE" == *.xcstrings && -f "$ROOT/$FILE" ]] && ! cmp -s "$ROOT/$FILE" "$BASE/$FILE" 2>/dev/null; then
            python3 "$ROOT/scripts/dev/merge-xcstrings.py" "$BASE/$FILE" "$ROOT/$FILE" "$WS/$FILE" "$ROOT/$FILE"
            echo "merged catalog $FILE"
          elif [[ -f "$ROOT/$FILE" && -f "$BASE/$FILE" ]] && ! cmp -s "$ROOT/$FILE" "$BASE/$FILE"; then
            # The repository changed this file after the workspace was created: three-way merge
            # instead of overwriting the concurrent change. A conflict leaves the repository file
            # untouched and fails the merge so the owner resolves it in the workspace and re-runs.
            MERGED=$(mktemp)
            cp "$ROOT/$FILE" "$MERGED"
            if /usr/bin/git merge-file -q -L repository -L base -L workspace "$MERGED" "$BASE/$FILE" "$WS/$FILE"; then
              cp "$MERGED" "$ROOT/$FILE"
              echo "merged (3-way) $FILE"
            else
              echo "CONFLICT $FILE: the repository changed it concurrently; apply the repository's change (diff $BASE/$FILE $ROOT/$FILE) to the workspace copy, then run merge again"
              CONFLICTS=1
            fi
            rm -f "$MERGED"
          else
            mkdir -p "$ROOT/${FILE:h}"
            cp "$WS/$FILE" "$ROOT/$FILE"
            echo "copied $FILE"
          fi
          ;;
      esac
    done
    [[ ${CONFLICTS:-0} -eq 0 ]] || { echo "✗ merge finished with conflicts (see CONFLICT lines)"; exit 1; }
    ;;
  remove)
    # Unregister the workspace's app builds from Launch Services first: every copy shares the
    # bundle identifier, and stale registrations make the Dock and Finder show outdated icons.
    LSREGISTER=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
    if [[ -d "$WS/build" ]]; then
      find "$WS/build" -name '*.app' -type d -prune -print0 2>/dev/null | xargs -0 -n 50 "$LSREGISTER" -u 2>/dev/null || true
    fi
    # Test probes may leave locked items or deny-ACLs behind; clear them first.
    for DIR in "$WS" "$BASE"; do
      [[ -d "$DIR" ]] || continue
      chflags -R nouchg "$DIR" 2>/dev/null || true
      chmod -RN "$DIR" 2>/dev/null || true
      chmod -R u+rwx "$DIR" 2>/dev/null || true
    done
    rm -rf "$WS" "$BASE" "$WSROOT/$NAME".files.*
    ;;
  *)
    echo "unknown command $COMMAND"; exit 2 ;;
esac
