#!/bin/zsh
# The version of the next release and its release-notes skeleton (`make bump VERSION=x.y.z`).
#
#   scripts/bump-version.sh <version> [--build N] [--dry-run] [--root DIR]
#       sets MARKETING_VERSION and CURRENT_PROJECT_VERSION in project.yml (the build number defaults
#       to the current one plus 1) and adds "## [<version>] - Unreleased" with a "[RELEASE NOTES]" line
#       to CHANGELOG.md. Parts that already exist are left alone, so a second run changes nothing.
#   scripts/bump-version.sh --mark-released <YYYY-MM-DD> [--version V] [--dry-run] [--root DIR]
#       gives the version (default: MARKETING_VERSION of project.yml) its release date in its
#       CHANGELOG.md heading.
#
# Every run prints a unified diff of what it changes (--dry-run: only the diff). --root works on
# another copy of the repository (tests). Afterwards, write the notes in CHANGELOG.md and the
# "What's new" section of App/Help/en/index.html (docs/RELEASING.md).
set -euo pipefail
ROOT=${0:A:h:h}
usage() { sed -n '2,20p' "$ZSH_ARGZERO" | sed 's/^# \{0,1\}//'; }

MODE=bump
VERSION=""
BUILD=""
DATE=""
DRY_RUN=0
while (( $# )); do
  case "$1" in
    --build) BUILD=${2:-}; shift ;;
    --mark-released) MODE=release; DATE=${2:-}; shift ;;
    --version) VERSION=${2:-}; shift ;;
    --dry-run|-n) DRY_RUN=1 ;;
    --root) ROOT=${2:-}; shift ;;
    -h|--help) usage; exit 0 ;;
    -*) echo "✗ Unknown option $1 (see scripts/bump-version.sh --help)"; exit 2 ;;
    *) [[ -z "$VERSION" ]] || { echo "✗ Give one version"; exit 2; }; VERSION=$1 ;;
  esac
  shift
done
[[ -n "$ROOT" && -f "$ROOT/project.yml" ]] || { echo "✗ $ROOT/project.yml not found (wrong --root?)"; exit 1; }
command -v python3 >/dev/null || { echo "✗ python3 is missing (it comes with the Xcode command line tools)"; exit 1; }
if [[ "$MODE" == bump && -z "$VERSION" ]]; then usage; exit 2; fi

python3 -I - "$ROOT" "$MODE" "$VERSION" "$BUILD" "$DATE" "$DRY_RUN" <<'PY'
import datetime, difflib, os, re, sys

root, mode, version, build, date, dry_run = sys.argv[1:7]
dry_run = dry_run == "1"
paths = {
    "project": os.path.join(root, "project.yml"),
    "changelog": os.path.join(root, "CHANGELOG.md"),
}

def fail(message):
    print(f"✗ {message}")
    sys.exit(1)

def read(key):
    with open(paths[key], encoding="utf-8") as handle:
        return handle.read()

def numbers(text):
    return tuple(int(part) for part in text.split("."))

def setting(text, name):
    match = re.search(rf'^(\s+{name}:\s*)"?([^"\n]*?)"?\s*$', text, re.M)
    return match.group(2) if match else None

def set_setting(text, name, value):
    pattern = re.compile(rf'^(\s+{name}:\s*)("?)[^"\n]*?("?)(\s*)$', re.M)
    if len(pattern.findall(text)) != 1:
        fail(f"project.yml: expected exactly one {name} line")
    return pattern.sub(lambda m: f'{m.group(1)}"{value}"{m.group(4)}', text, count=1)

project = read("project")
current_version = setting(project, "MARKETING_VERSION")
current_build = setting(project, "CURRENT_PROJECT_VERSION")

originals = {key: read(key) for key in paths}
updated = dict(originals)
notes = []

if mode == "bump":
    if not re.fullmatch(r"[0-9]+(\.[0-9]+){1,3}", version):
        fail(f"\"{version}\" is not a dotted version such as 1.0.1")
    if build:
        if not build.isdigit() or int(build) < 1:
            fail(f"--build \"{build}\" is not a positive whole number")
    else:
        build = str(int(current_build) + 1) if (current_build or "").isdigit() else "1"
    if current_version and re.fullmatch(r"[0-9]+(\.[0-9]+){1,3}", current_version) and numbers(version) < numbers(current_version):
        notes.append(f"⚠︎ {version} is lower than the current MARKETING_VERSION {current_version}")

    text = set_setting(project, "MARKETING_VERSION", version)
    updated["project"] = set_setting(text, "CURRENT_PROJECT_VERSION", build)

    changelog = originals["changelog"]
    if not re.search(rf"^## \[{re.escape(version)}\]", changelog, re.M):
        section = f"## [{version}] - Unreleased\n\n- [RELEASE NOTES]\n\n"
        first = re.search(r"^## \[", changelog, re.M)
        if first:
            changelog = changelog[:first.start()] + section + changelog[first.start():]
        else:
            changelog = changelog.rstrip("\n") + "\n\n" + section.rstrip("\n") + "\n"
        updated["changelog"] = changelog

    summary = f"MacExplorer {version} ({build})"
else:
    version = version or current_version or ""
    try:
        day = datetime.date.fromisoformat(date)
    except ValueError:
        fail(f"--mark-released needs a date YYYY-MM-DD, not \"{date}\"")
    if not re.fullmatch(r"[0-9]+(\.[0-9]+){1,3}", version):
        fail(f"\"{version}\" is not a dotted version")
    heading = re.compile(rf"^## \[{re.escape(version)}\] - Unreleased[ \t]*$", re.M)
    updated["changelog"] = heading.sub(f"## [{version}] - {day.isoformat()}", originals["changelog"], count=1)
    if not re.search(rf"^## \[{re.escape(version)}\]", updated["changelog"], re.M):
        notes.append(f"⚠︎ CHANGELOG.md has no section for {version}")
    summary = f"MacExplorer {version} released on {day.isoformat()}"

changed = [key for key in paths if updated[key] != originals[key]]
for key in changed:
    relative = os.path.relpath(paths[key], root)
    sys.stdout.writelines(difflib.unified_diff(originals[key].splitlines(True), updated[key].splitlines(True), f"a/{relative}", f"b/{relative}"))
for note in notes:
    print(note)
if not changed:
    print(f"✓ Nothing to change: {summary} is already recorded")
    sys.exit(0)
if dry_run:
    print(f"Dry run: {summary}; nothing written.")
    sys.exit(0)
for key in changed:
    with open(paths[key], "w", encoding="utf-8") as handle:
        handle.write(updated[key])
    print(f"✓ Updated {os.path.relpath(paths[key], root)}")
if mode == "bump":
    print(f"✓ {summary}. Next: replace [RELEASE NOTES] in CHANGELOG.md and update \"What's new\" in")
    print("  App/Help/en/index.html (docs/RELEASING.md)")
else:
    print(f"✓ {summary}")
PY
