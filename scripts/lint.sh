#!/bin/zsh
# Static checks for MacExplorer (`make lint`). Every check runs; the script fails if any of them
# has findings.
#
#   1. Localization completeness (scripts/l10n-check.swift).
#
#   2. Forbidden patterns in the Swift sources. A rule matches the code part of a line only: full-line
#      comments and trailing `//` comments never count (string literals do). A line that is a
#      genuine exception carries "// lint:allow <reason>". Known defects that wait for their
#      owner's fix are listed in scripts/lint-baseline.txt ("RULE|path|code", the code exactly as
#      a finding prints it); the owners shrink that file to zero, and an entry that no longer
#      matches anything is reported as a warning so that it gets removed.
#      Scopes: SOURCES = Packages/*/Sources and App/Sources; PRODUCTION = SOURCES without the
#      test-only ExplorerTestSupport package; UI = ExplorerDesign, ExplorerBrowserUI,
#      ExplorerChromeUI, ExplorerDialogsUI and App/Sources.
#
#      PRINT, NSLOG, TRY, FATAL (SOURCES)  no print( or NSLog( (use Log), no try!, no fatalError(.
#      FLIPPED (SOURCES)  every `override var isFlipped` is nonisolated: AppKit reads it off the main
#               thread (beginDraggingSession converts the dragging items' frames concurrently), and a
#               main-actor override traps in the Swift 6 isolation check.
#      LITERAL (SOURCES)  no user-facing string literal that bypasses loc(...): NSMenuItem(title: "…",
#               .title = "…", messageText, informativeText, toolTip, placeholderString,
#               setAccessibilityLabel("…"), SwiftUI Text/Button/Label/Toggle/Section/Picker/Menu/
#               LabeledContent("…"), .help("…"), .navigationTitle("…").
#      OPS-G018 (PRODUCTION)  descriptors: no select()/pselect() call (five or six unlabelled
#               arguments, or Darwin.select) and no fd_set/FD_SET/FD_ZERO/FD_CLR/FD_ISSET/FD_COPY
#               (FD_SETSIZE is 1024, MacExplorer raises the limit to 10240); every POSIX open()/
#               openat() names O_CLOEXEC in the call itself. A call counts as POSIX when its oflag
#               argument (2nd of open, 3rd of openat) starts with O_ or is a variable named
#               *flag(s)/oflag; labelled Swift methods called open(…) never match.
#      OPS-G035 (PRODUCTION)  no sentence assembled from localized fragments: no loc(…)/locDynamic(…)
#               result joined with + or +=, and no \(loc(…)) interpolated into another string.
#               Joins of complete units (file name + extension, "name, state" VoiceOver labels,
#               separate lines or sentences) carry lint:allow with that reason.
#      MAC-G087 (UI)  no hard-coded date pattern (dateFormat =, "yyyy, "dd.MM, "MM/dd) and no
#               hard-coded decimal separator (decimalSeparator =, String(format: "%.1f") and other
#               floating-point formats, replacingOccurrences(of: ".", with: ",") and back); numbers
#               and dates come from Foundation formatters with Locale.autoupdatingCurrent.
#      A11Y-G112 (PRODUCTION)  no hard-coded double-click interval, only NSEvent.doubleClickInterval:
#               nothing named doubleClick… is assigned, passed or compared to a number literal, and
#               no event-timestamp difference is compared to a sub-second literal.
#      DEV-198 (PRODUCTION)  MacExplorer never changes Finder's preferences and never quits Finder:
#               no CFPreferencesSetValue/SetAppValue/SetMultiple (the one sanctioned writer of
#               foreign preferences, CFPreferencesStore for NSFileViewer and Dock tiles, carries
#               lint:allow), no write through a com.apple.finder UserDefaults suite or `defaults
#               write com.apple.finder`, no killall Finder, no terminate()/forceTerminate()/kill of
#               Finder, no AppleScript "quit" to Finder and no kAEQuitApplication.
#      OPS-052 (PRODUCTION, VIEW-146)  no hard-coded colour constructors outside ExplorerDesign's
#               Theme/ folder: NSColor(red:|srgbRed:|calibratedRed:|deviceRed:|displayP3Red:|white:|
#               calibratedWhite:|deviceWhite:|hue:|calibratedHue:|deviceHue:…), CGColor(red:|srgbRed:|
#               gray:…), SwiftUI Color(red:|white:|hue:|.sRGB…), #colorLiteral. Colours derived from
#               user settings or image pixels, and rendered bitmap content (thumbnails), carry
#               lint:allow.
#      VIEW-146 (item views)  the item views draw with Theme/ItemStyle tokens only: no NSColor(…) or
#               CGColor(…) constructor and no fixed named colour (NSColor.white, .systemBlue, …) in
#               ExplorerDesign Items/*.swift (except TagDotsView.swift, the tag palette) and
#               ExplorerBrowserUI Grid/GridItemView.swift, Grid/NameLabelLayout.swift,
#               Details/DetailsCells.swift, Gallery/GalleryViews.swift, Home/HomeViews.swift. The
#               regex is the one of the ItemViewColorLintTests of ExplorerDesignTests and
#               ExplorerBrowserUITests.
#      A11Y-G121 (PRODUCTION)  no NSSound.beep(), NSBeep() or AudioServicesPlayAlertSound outside the
#               sanctioned feedback types, ExplorerModel's UserFeedback (Feedback/UserFeedback.swift)
#               and ExplorerSystem's UISoundPlayer; the UISoundPlaying beep behind UserFeedback
#               carries lint:allow. Everything else reports through UserFeedback, which shows a
#               message and posts an announcement together with the beep.
#      A11Y-G083 (UI)  no literal font size: `ofSize:\s*[0-9]` (the regex of the package
#               ItemViewColorLintTests), SwiftUI .system(size: 13) and NSFont(name:size: 13); sizes
#               come from Typography (the system's size 0 and decorative symbol sizes carry
#               lint:allow).
#
#   3. Traceability (scripts/traceability.swift): research IDs ↔ specification ↔ CHECK.md, and every
#      test suite named in a CHECK.md "Verified by:" line exists in Packages/*/Tests or AppTests and
#      runs in the default test plan (A11Y-G136; known stale names in scripts/verified-by-allowlist.txt).
#
#   4. Layering: a package imports only the Explorer packages it depends on (scripts/packages.txt),
#      and its Package.swift declares them.
#
#   5. Identifiers (D-83): no file keeps the former bundle identifier prefix except the
#      decision log, the changelog and the cleanup hint of docs/DEVELOPMENT.md.
set -uo pipefail
ROOT=${0:A:h:h}
cd "$ROOT"
STATUS=0
GREP=/usr/bin/grep

echo "▸ Localization"
swift scripts/l10n-check.swift "$ROOT" || STATUS=1

echo "▸ Forbidden patterns"
SOURCES=(Packages/*/Sources App/Sources)
PRODUCTION=(${SOURCES:#Packages/ExplorerTestSupport/Sources})
UI=(Packages/ExplorerDesign/Sources Packages/ExplorerBrowserUI/Sources Packages/ExplorerChromeUI/Sources
    Packages/ExplorerDialogsUI/Sources App/Sources)

export LINT_BASELINE=$ROOT/scripts/lint-baseline.txt
export LINT_USED=$(mktemp -t macexplorer-lint)
trap 'rm -f "$LINT_USED"' EXIT

# Input "path:line:code"; drops files whose path matches $LINT_EXCLUDE (an awk regex) and removes
# the `//` comment of the code (a `//` inside a string literal stays).
STRIP_COMMENTS='
{
  match($0, /^[^:]*:[0-9]+:/)
  head = substr($0, 1, RLENGTH); path = substr($0, 1, index($0, ":") - 1); code = substr($0, RLENGTH + 1)
  if (ENVIRON["LINT_EXCLUDE"] != "" && path ~ ENVIRON["LINT_EXCLUDE"]) next
  out = ""; inString = 0; n = length(code)
  for (i = 1; i <= n; i++) {
    c = substr(code, i, 1)
    if (inString) {
      if (c == "\\") { out = out c substr(code, i + 1, 1); i++; continue }
      if (c == "\"") inString = 0
    } else if (c == "\"") {
      inString = 1
    } else if (c == "/" && substr(code, i + 1, 1) == "/") {
      break
    }
    out = out c
  }
  sub(/[ \t]+$/, "", out)
  print head out
}'

# Input "path:line:code"; drops the findings listed in $LINT_BASELINE for rule $LINT_TAG (each
# entry covers one occurrence, so identical lines need one entry each) and records them in
# $LINT_USED.
APPLY_BASELINE='
BEGIN {
  while ((getline entry < ENVIRON["LINT_BASELINE"]) > 0) {
    sub(/[ \t\r]+$/, "", entry)
    if (entry ~ /^[ \t]*(#|$)/) continue
    known[entry]++
  }
}
{
  match($0, /^[^:]*:[0-9]+:/)
  path = substr($0, 1, index($0, ":") - 1)
  code = substr($0, RLENGTH + 1); gsub(/^[ \t]+|[ \t]+$/, "", code)
  key = ENVIRON["LINT_TAG"] "|" path "|" code
  if (known[key] > 0) { known[key]--; print key >> ENVIRON["LINT_USED"]; next }
  print
}'

# check [--exclude <awk regex over paths>] [--unless <grep -E regex>] <rule> <description> <grep -E regex> [<path>…]
# Reports the lines of the Swift files under <path>… (default: PRODUCTION) whose code matches the
# regex, unless the line carries lint:allow, matches the --unless regex, or is in the baseline.
check() {
  local exclude='' unless=''
  while [[ $1 == --* ]]; do
    case $1 in
      --exclude) exclude=$2 ;;
      --unless) unless=$2 ;;
      *) echo "✗ scripts/lint.sh: unknown check option $1"; STATUS=1; return ;;
    esac
    shift 2
  done
  local tag=$1 description=$2 pattern=$3
  shift 3
  local -a paths
  paths=("$@")
  (( $#paths )) || paths=("${PRODUCTION[@]}")
  local p
  for p in "${paths[@]}"; do
    [[ -e $p ]] || { echo "✗ [$tag] $description: the checked path $p does not exist (update scripts/lint.sh)"; STATUS=1; return; }
  done
  local hits
  hits=$($GREP -rnHE --include='*.swift' -e "$pattern" -- "${paths[@]}" 2>/dev/null \
    | $GREP -av 'lint:allow' \
    | LINT_EXCLUDE=$exclude awk "$STRIP_COMMENTS" \
    | $GREP -aE -e "$pattern" \
    | { if [[ -n $unless ]]; then $GREP -avE -e "$unless"; else cat; fi } \
    | LINT_TAG=$tag awk "$APPLY_BASELINE" || true)
  if [[ -n $hits ]]; then
    local -a lines
    lines=("${(@f)hits}")
    echo "✗ [$tag] $description:"
    print -rl -- "${(@)lines[1,40]}" | sed 's/^/    /'
    (( $#lines > 40 )) && echo "    … and $(( $#lines - 40 )) more"
    STATUS=1
  fi
}

check PRINT "print() in production code (use Log)" '(^|[^a-zA-Z_.])print\(' "${SOURCES[@]}"
check NSLOG "NSLog in production code (use Log)" 'NSLog\(' "${SOURCES[@]}"
check TRY "try! in production code" 'try!' "${SOURCES[@]}"
check FATAL "fatalError in production code" 'fatalError\(' "${SOURCES[@]}"
check --unless 'nonisolated' FLIPPED "isFlipped override without nonisolated (AppKit reads it off the main thread)" 'override var isFlipped\b' "${SOURCES[@]}"
check LITERAL "user-facing literal bypasses loc()" '(NSMenuItem\(title: "[^"]+"|\.title = "[^"]+"|messageText = "[^"]+"|informativeText = "[^"]+"|toolTip = "[^"]+"|placeholderString = "[^"]+"|setAccessibilityLabel\("[^"]+"|(Text|Button|Label|Toggle|Section|Picker|Menu|LabeledContent)\("[^"]+"|\.help\("[^"]+"|\.navigationTitle\("[^"]+")' "${SOURCES[@]}"

# OPS-G018
check OPS-G018 "select()/fd_set in production code (FD_SETSIZE is 1024; use kqueue, DispatchSource or poll)" \
  '(^|[^A-Za-z0-9_.])(Darwin\.)?p?select\([^,():]+(,[^,():]+){4,5}\)|\bDarwin\.p?select\(|\bfd_set\b|\bFD_(SET|ZERO|CLR|ISSET|COPY)\b|__darwin_fd_(set|zero|clr|isset)'
OPEN_ARG='([^,()]|\([^()]*\))+'
OFLAG='\s*(O_[A-Z]|[A-Za-z_]*([Ff]lags?|oflag)([^:A-Za-z0-9_]|$))'
check --unless 'O_CLOEXEC' OPS-G018 "open()/openat() without O_CLOEXEC in the call (child processes would inherit the descriptor)" \
  '(^|[^A-Za-z0-9_.])(Darwin\.)?open\('"$OPEN_ARG"','"$OFLAG"'|(^|[^A-Za-z0-9_.])(Darwin\.)?openat\('"$OPEN_ARG"','"$OPEN_ARG"','"$OFLAG"

# OPS-G035
check OPS-G035 "sentence assembled from loc() fragments (use one localized string with placeholders)" \
  '\bloc(Dynamic)?\("([^"\\]|\\.)*"[^()"]*\)\s*\+|\bloc(Dynamic)?\([^()"]*\)\s*\+|\+=?\s*loc(Dynamic)?\(|\\\(\s*loc(Dynamic)?\('

# MAC-G087
check MAC-G087 "hard-coded date pattern in UI code (use DateFormatterStyle / FormatStyle with the current locale)" \
  '\bdateFormat\s*=([^=]|$)|"yyyy|"dd\.MM|"MM/dd' "${UI[@]}"
check MAC-G087 "hard-coded decimal separator in UI code (use NumberFormatter / FormatStyle with the current locale)" \
  '\bdecimalSeparator\s*=([^=]|$)|String\(format:\s*"[^"]*%[-+ #0-9]*(\.[0-9]+)?l?[fFeEgG]|replacingOccurrences\(of:\s*"[.,]",\s*with:\s*"[.,]"' "${UI[@]}"

# A11Y-G112
DOUBLE_CLICK='[dD]ouble_?[cC]lick[A-Za-z]*'
NUMBER='(\.?[A-Za-z]+\()?\.?[0-9]'
check A11Y-G112 "hard-coded double-click interval (use NSEvent.doubleClickInterval)" \
  "${DOUBLE_CLICK}"'\s*(:\s*[A-Za-z]+\s*)?=\s*\{?\s*'"$NUMBER|${DOUBLE_CLICK}"':\s*\{?\s*'"$NUMBER|${DOUBLE_CLICK}"'(\(\))?\s*[<>]=?\s*\.?[0-9]|[0-9]\s*[<>]=?\s*[A-Za-z_.]*'"${DOUBLE_CLICK}"'|timestamp[^<>=;]*[<>]=?\s*0?\.[0-9]'

# DEV-198
check DEV-198 "writes Finder's preferences or quits Finder (MacExplorer coexists with Finder)" \
  '\bCFPreferencesSet(App)?Value\b|\bCFPreferencesSetMultiple\b|com\.apple\.finder"\)?\??\.(set|setValue|removeObject|setPersistentDomain|removePersistentDomain)\(|(setPersistentDomain|removePersistentDomain)\([^)]*com\.apple\.finder|"(write|delete)",\s*"com\.apple\.finder"|defaults +(write|delete) +com\.apple\.finder|killall.*"Finder"|"Finder".*killall|[Ff]inder.*\.(terminate|forceTerminate)\(\)|\bkill\([^)]*[Ff]inder|application \\?"Finder\\?" to quit|quit application \\?"Finder|\bkAEQuitApplication\b'

# OPS-052 / VIEW-146
check --exclude '^Packages/ExplorerDesign/Sources/ExplorerDesign/Theme/' OPS-052 "hard-coded colour outside ExplorerDesign's theme (use a Theme token or a semantic system colour)" \
  '\b(NSColor|UIColor)\((red|srgbRed|calibratedRed|deviceRed|displayP3Red|white|calibratedWhite|deviceWhite|genericGamma22White|hue|calibratedHue|deviceHue|deviceCyan)\s*:|\bCGColor\((red|srgbRed|gray|genericRGBRed|genericGrayGamma2_2Gray|genericCMYKCyan)\s*:|(^|[^A-Za-z0-9_.])Color\((red|white|hue)\s*:|(^|[^A-Za-z0-9_.])Color\(\.(sRGB|sRGBLinear|displayP3)\b|#colorLiteral\('
BROWSER=Packages/ExplorerBrowserUI/Sources/ExplorerBrowserUI
check --exclude '/Items/TagDotsView[.]swift$' VIEW-146 "hard-coded colour in an item view (use Theme / ItemStyle tokens)" \
  '\b(NSColor|CGColor)\s*\(|\bNSColor\.(white|black|red|green|blue|yellow|orange|purple|brown|cyan|magenta|gray|lightGray|darkGray|system[A-Z][A-Za-z0-9_]*)\b|[:(,=?]\s*\.(white|black|red|green|blue|yellow|orange|purple|brown|cyan|magenta|gray|lightGray|darkGray|system(Red|Green|Blue|Orange|Yellow|Pink|Purple|Teal|Indigo|Brown|Mint|Cyan|Gray))\b' \
  Packages/ExplorerDesign/Sources/ExplorerDesign/Items "$BROWSER/Grid/GridItemView.swift" "$BROWSER/Grid/NameLabelLayout.swift" \
  "$BROWSER/Details/DetailsCells.swift" "$BROWSER/Gallery/GalleryViews.swift" "$BROWSER/Home/HomeViews.swift"

# A11Y-G121
check --exclude '^(Packages/ExplorerModel/Sources/ExplorerModel/Feedback/UserFeedback|Packages/ExplorerSystem/Sources/ExplorerSystem/Environment/UISoundPlayer)[.]swift$' \
  A11Y-G121 "beep outside UserFeedback (a beep always comes with a visible message and an announcement)" \
  'NSSound\.beep\(\)|(^|[^A-Za-z0-9_.])NSBeep\(\)|\bAudioServicesPlayAlertSound\('

# A11Y-G083
check A11Y-G083 "literal font size in UI code (use Typography)" 'ofSize:\s*[0-9]|\bsystem\(size:\s*[0-9]|NSFont\(name:[^)]*size:\s*[0-9]' "${UI[@]}"

if [[ -f $LINT_BASELINE ]]; then
  awk '
    FILENAME == ARGV[1] { used[$0]++; next }
    { entry = $0; sub(/[ \t\r]+$/, "", entry) }
    entry ~ /^[ \t]*(#|$)/ { next }
    used[entry] > 0 { used[entry]--; next }
    { print "⚠ scripts/lint-baseline.txt: no longer found (fixed or changed), remove the entry: " entry }
  ' "$LINT_USED" "$LINT_BASELINE"
fi

echo "▸ Traceability"
swift scripts/traceability.swift || STATUS=1

echo "▸ Layering"
while IFS='|' read -r NAME DEPS MAIN; do
  [[ -z "$NAME" ]] && continue
  ALLOWED=" $NAME ${DEPS//,/ } "
  IMPORTS=$($GREP -rhoE --include='*.swift' '^(@testable )?import Explorer[A-Za-z]+' "Packages/$NAME/Sources" 2>/dev/null | awk '{print $NF}' | sort -u)
  for IMPORT in ${(f)IMPORTS}; do
    if [[ "$ALLOWED" != *" $IMPORT "* ]]; then
      echo "✗ $NAME imports $IMPORT, which is not one of its dependencies (scripts/packages.txt)"
      STATUS=1
    fi
  done
  for DEP in ${(s:,:)DEPS}; do
    $GREP -q "path: \"../$DEP\"" "Packages/$NAME/Package.swift" || { echo "✗ $NAME/Package.swift lacks dependency $DEP"; STATUS=1; }
  done
done < scripts/packages.txt

echo "▸ Identifiers"
# D-83: every identifier uses the de.macexplorer prefix. The former prefix may appear only
# in the decision log (PLAN.md), the changelog and the optional cleanup hint of docs/DEVELOPMENT.md
# (its lines name the "former identifier" or are the cleanup command).
FORMER='local[.]macexplorer'
FINDINGS=$($GREP -rnIE "$FORMER" --exclude-dir=build --exclude-dir=.build --exclude-dir=.git --exclude-dir=DerivedData \
  --exclude-dir=MacExplorer.xcodeproj --exclude-dir=node_modules --exclude-dir=.claude . 2>/dev/null \
  | $GREP -vE '^[.]/(PLAN|CHANGELOG)[.]md:' \
  | $GREP -vE '^[.]/docs/DEVELOPMENT[.]md:[0-9]+:.*(former identifier|`defaults delete local[.]macexplorer)')
if [[ -n "$FINDINGS" ]]; then
  echo "$FINDINGS" | sed 's/^/✗ former identifier prefix (use de.macexplorer, D-83): /'
  STATUS=1
fi

if [[ $STATUS -eq 0 ]]; then echo "✓ Lint passed"; else echo "✗ Lint failed"; fi
exit $STATUS
