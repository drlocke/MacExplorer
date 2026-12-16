#!/usr/bin/python3 -I
"""Extracts the English and German UI terms of macOS system bundles into one diffable JSON file.

Developer tool for the verification procedure of OPS-G041 (see docs/LOCALIZATION.md). It reads
the string tables of Finder (and, on request, AppKit, Foundation, DesktopServices and Disk
Utility) read-only and writes them, sorted, to the JSON file given as argument. Re-run it on each
new macOS major release and diff the result against the previous one to spot changed system terms
that MacExplorer's catalogs quote or mirror (Localization/Glossary.json).

Nothing it reads is bundled with MacExplorer: MacExplorer writes its own sentences, and system
string tables are never copied into the app. The script therefore refuses to write into the
sources of the app or its packages.

Usage (run it isolated, so that nothing from the current directory is imported):
    python3 -I scripts/extract-system-terms.py OUTPUT.json
    python3 -I scripts/extract-system-terms.py OUTPUT.json --all-known
    python3 -I scripts/extract-system-terms.py OUTPUT.json --bundle "/System/Applications/Utilities/Disk Utility.app" --language en --language de

Sources per bundle (in its Resources folder):
  <language>.lproj/*.strings      converted with `plutil -convert json` (old-style text, XML and
                                  binary .strings files)
  <language>.lproj/*.stringsdict  read with plistlib (plural rules)
  *.loctable                      read with plistlib (one table holding every language)

Output: {"bundles": {name: {"path", "version", "tables": {table file: {key: {language: value}}}}},
"languages": [...], "system": {"productVersion", "buildVersion"}, "tool": ...}, with sorted keys,
two-space indentation and no timestamp, so that two runs on the same system are byte-identical.
"""

import argparse
import base64
import datetime
import json
import os
import pathlib
import plistlib
import subprocess
import sys
import tempfile

TOOL = "scripts/extract-system-terms.py"
PLUTIL = "/usr/bin/plutil"
SW_VERS = "/usr/bin/sw_vers"

DEFAULT_BUNDLES = ["/System/Library/CoreServices/Finder.app"]
KNOWN_BUNDLES = DEFAULT_BUNDLES + [
    "/System/Library/Frameworks/AppKit.framework",
    "/System/Library/Frameworks/Foundation.framework",
    "/System/Library/PrivateFrameworks/DesktopServicesPriv.framework",
    "/System/Applications/Utilities/Disk Utility.app",
]
DEFAULT_LANGUAGES = ["en", "de"]

# The repository root (this file lives in scripts/); output inside these folders could end up in
# the app bundle.
REPOSITORY = pathlib.Path(__file__).resolve().parent.parent
BUNDLED_SOURCES = [REPOSITORY / "App", REPOSITORY / "Packages"]

# A clean environment for the tools this script runs.
TOOL_ENVIRONMENT = {"PATH": "/usr/bin:/bin", "LANG": "en_US.UTF-8", "LC_ALL": "en_US.UTF-8"}


def warn(message):
    print(f"⚠︎ {message}", file=sys.stderr)


def jsonable(value):
    """Converts plist values (data, dates) into JSON values."""
    if isinstance(value, dict):
        return {str(key): jsonable(item) for key, item in value.items()}
    if isinstance(value, (list, tuple)):
        return [jsonable(item) for item in value]
    if isinstance(value, bytes):
        return {"$data": base64.b64encode(value).decode("ascii")}
    if isinstance(value, datetime.datetime):
        return {"$date": value.isoformat()}
    return value


def read_strings_file(path):
    """Reads a .strings file (text, XML or binary) through plutil, which never modifies it."""
    result = subprocess.run(
        [PLUTIL, "-convert", "json", "-o", "-", str(path)],
        capture_output=True, env=TOOL_ENVIRONMENT, check=False,
    )
    if result.returncode != 0:
        raise ValueError(result.stderr.decode("utf-8", "replace").strip() or f"plutil exit status {result.returncode}")
    table = json.loads(result.stdout.decode("utf-8"))
    if not isinstance(table, dict):
        raise ValueError("not a dictionary")
    return table


def read_plist_file(path):
    """Reads a binary or XML property list (.stringsdict, .loctable)."""
    with open(path, "rb") as handle:
        table = plistlib.load(handle)
    if not isinstance(table, dict):
        raise ValueError("not a dictionary")
    return jsonable(table)


def resources_folder(bundle):
    for candidate in (bundle / "Contents" / "Resources", bundle / "Resources"):
        if candidate.is_dir():
            return candidate
    return bundle


def bundle_version(bundle):
    for candidate in (bundle / "Contents" / "Info.plist", bundle / "Resources" / "Info.plist"):
        if candidate.is_file():
            try:
                with open(candidate, "rb") as handle:
                    info = plistlib.load(handle)
            except (OSError, plistlib.InvalidFileException, ValueError) as error:
                warn(f"{candidate}: {error}")
                return None
            short = info.get("CFBundleShortVersionString")
            build = info.get("CFBundleVersion")
            return " ".join(part for part in (short, f"({build})" if build else None) if part) or None
    return None


def add(tables, table, key, language, value):
    tables.setdefault(table, {}).setdefault(str(key), {})[language] = value


def extract_bundle(bundle, languages):
    """The tables of one bundle: {table file: {key: {language: value}}}."""
    resources = resources_folder(bundle)
    tables = {}
    for language in languages:
        folder = resources / f"{language}.lproj"
        if not folder.is_dir():
            continue
        for path in sorted(folder.iterdir()):
            try:
                if path.suffix == ".strings":
                    table = read_strings_file(path)
                elif path.suffix == ".stringsdict":
                    table = read_plist_file(path)
                else:
                    continue
            except (OSError, ValueError, plistlib.InvalidFileException, json.JSONDecodeError) as error:
                warn(f"{path}: skipped ({error})")
                continue
            for key, value in table.items():
                add(tables, path.name, key, language, value)
    for path in sorted(resources.glob("*.loctable")):
        try:
            table = read_plist_file(path)
        except (OSError, ValueError, plistlib.InvalidFileException) as error:
            warn(f"{path}: skipped ({error})")
            continue
        for language in languages:
            entries = table.get(language)
            if not isinstance(entries, dict):
                continue
            for key, value in entries.items():
                add(tables, path.name, key, language, value)
    return tables


def system_version():
    version = {}
    for key, flag in (("productVersion", "-productVersion"), ("buildVersion", "-buildVersion")):
        result = subprocess.run([SW_VERS, flag], capture_output=True, env=TOOL_ENVIRONMENT, check=False)
        if result.returncode == 0:
            version[key] = result.stdout.decode("utf-8").strip()
    return version


def is_inside(path, folder):
    try:
        path.relative_to(folder)
        return True
    except ValueError:
        return False


def main(arguments):
    parser = argparse.ArgumentParser(
        description="Extract the English and German terms of macOS system bundles into a sorted, diffable JSON file (OPS-G041).",
    )
    parser.add_argument("output", help="the JSON file to write (never inside App/ or Packages/ of the repository)")
    parser.add_argument("--bundle", action="append", default=[], metavar="PATH",
                        help="a bundle to read (repeatable; default: Finder.app)")
    parser.add_argument("--all-known", action="store_true",
                        help="read Finder, AppKit, Foundation, DesktopServicesPriv and Disk Utility")
    parser.add_argument("--language", action="append", default=[], metavar="CODE",
                        help="an .lproj language to read (repeatable; default: en and de)")
    options = parser.parse_args(arguments)

    output = pathlib.Path(options.output).expanduser().resolve()
    if any(is_inside(output, folder) for folder in BUNDLED_SOURCES):
        parser.error(f"{output} is inside the app's sources; system string tables must never be bundled")
    if output.suffix != ".json":
        parser.error("the output file must end in .json")

    bundles = list(dict.fromkeys((KNOWN_BUNDLES if options.all_known else []) + options.bundle)) or DEFAULT_BUNDLES
    languages = sorted(dict.fromkeys(options.language or DEFAULT_LANGUAGES))

    document = {"bundles": {}, "languages": languages, "system": system_version(), "tool": TOOL}
    key_count = 0
    for bundle_path in bundles:
        bundle = pathlib.Path(bundle_path)
        if not bundle.is_dir():
            warn(f"{bundle}: not found, skipped")
            continue
        tables = extract_bundle(bundle, languages)
        if not tables:
            warn(f"{bundle}: no string tables for {', '.join(languages)}")
        key_count += sum(len(entries) for entries in tables.values())
        name = bundle.name
        if name in document["bundles"]:
            name = str(bundle)
        document["bundles"][name] = {"path": str(bundle), "version": bundle_version(bundle), "tables": tables}
    if not any(entry["tables"] for entry in document["bundles"].values()):
        print("✗ No string table could be read", file=sys.stderr)
        return 1

    text = json.dumps(document, ensure_ascii=False, indent=2, sort_keys=True) + "\n"
    output.parent.mkdir(parents=True, exist_ok=True)
    # Write atomically: a failed run never leaves a truncated file behind for the diff.
    descriptor, temporary = tempfile.mkstemp(prefix=".extract-system-terms-", suffix=".json", dir=output.parent)
    try:
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            handle.write(text)
        # mkstemp creates the file for the owner only; give it the permissions of a normal file.
        mask = os.umask(0)
        os.umask(mask)
        os.chmod(temporary, 0o666 & ~mask)
        os.replace(temporary, output)
    except BaseException:
        if os.path.exists(temporary):
            os.unlink(temporary)
        raise
    table_count = sum(len(entry["tables"]) for entry in document["bundles"].values())
    print(f"✓ Wrote {output}: {len(document['bundles'])} bundle(s), {table_count} tables, {key_count} keys, languages {', '.join(languages)}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
