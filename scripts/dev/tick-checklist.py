#!/usr/bin/env python3
"""Ticks the CHECK.md feature criteria that an audit verdict and a test run prove.

    python3 scripts/dev/tick-checklist.py --xcresult build/DerivedData.noindex/Logs/Test/<run>.xcresult
    python3 scripts/dev/tick-checklist.py --xcresult <full run> --xcresult <re-run> --write
    python3 scripts/dev/tick-checklist.py --xcresult build/test-results.json   (an xcresulttool export)

A feature section (`### ID · Name (P0)`) gets its criteria ticked when
  - the latest audit verdict for the ID in build/audit/round<N>-*.md is DONE (a later round
    overrides an earlier one; lines read "ID · VERDICT · notes"),
  - every suite named in its "Verified by" lines (`ExplorerCoreTests/SorterTests`,
    `AppTests/NavigationE2ETests`) ran and passed in the given test results (a suite that failed
    in the first result and passed in a later one, such as a re-run alone, counts as passed and
    is reported); a section that names no suite relies on the audit alone unless it names a
    manual procedure, and
  - the section has no "Known limitation" note.
Criteria that mention a manual procedure ("manual", see docs/RELEASING.md "Checklist") stay
unticked, and so do "Verified by" lines that name one. A cross-reference (`- [ ] ID → see X, Y`)
is ticked when every feature section it names is completely ticked. The release gates (§0) are
not touched. The script only adds ticks; without --write it prints what it would do.
"""
import argparse
import json
import re
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ID = r"[A-Z][A-Z0-9]+-G?[0-9]+[a-z]?"
SECTION = re.compile(r"^### (" + ID + r") · .*\((P[012])\)")
CROSS_REFERENCE = re.compile(r"^- \[( |x)\] (" + ID + r") →(.*)$")
VERDICT = re.compile(r"^(" + ID + r") · (DONE|PARTIAL|MISSING|UNTESTED|WRONG) ·")
SUITE = re.compile(r"\b([A-Z][A-Za-z]*Tests)/([A-Za-z_][A-Za-z0-9_]*)")
MANUAL = re.compile(r"manual", re.IGNORECASE)
PASSING = {"Passed", "Expected Failure"}


def latest_verdicts(audit: Path) -> dict:
    def order(path: Path):
        match = re.match(r"round(\d+)-", path.name)
        return (int(match.group(1)) if match else 0, path.name)

    verdicts = {}
    for path in sorted(audit.glob("round*-*.md"), key=order):
        for line in path.read_text(encoding="utf-8").splitlines():
            match = VERDICT.match(line)
            if match:
                verdicts[match.group(1)] = (match.group(2), path.name)
    return verdicts


def case_results(xcresult: str) -> dict:
    """(test bundle, test identifier) → result ("Passed", "Failed", …) for every test case.

    The identifier is the type path of the case ("AppE2E/RenameDeleteE2ETests/f2Renames()"); a
    suite node's own name may be its display name (`@Suite("AQS evaluator")`), so suites are
    taken from the identifier."""
    if xcresult.endswith(".json"):
        # An export of `xcrun xcresulttool get test-results tests --path <bundle>` (Xcode prunes
        # older result bundles from DerivedData, so keep the export of a long run).
        tree = json.loads(Path(xcresult).read_text(encoding="utf-8"))
    else:
        output = subprocess.run(
            ["xcrun", "xcresulttool", "get", "test-results", "tests", "--path", xcresult],
            check=True, capture_output=True, text=True).stdout
        tree = json.loads(output)
    cases = {}

    def walk(node, bundle):
        kind = node.get("nodeType")
        if kind == "Unit test bundle":
            bundle = node.get("name")
        if kind == "Test Case":
            cases[(bundle, node.get("nodeIdentifier") or node.get("name"))] = node.get("result")
            return
        for child in node.get("children", []):
            walk(child, bundle)

    for node in tree.get("testNodes", []):
        walk(node, None)
    return cases


def suite_results(cases: dict) -> dict:
    """(test bundle, suite type name) → "passed" | "failed" | "skipped"."""
    grouped = defaultdict(list)
    for (bundle, identifier), result in cases.items():
        for suite in identifier.split("/")[:-1]:
            grouped[(bundle, suite)].append(result)
    results = {}
    for key, values in grouped.items():
        if any(value == "Failed" for value in values):
            results[key] = "failed"
        elif any(value in PASSING for value in values):
            results[key] = "passed"
        else:
            results[key] = "skipped"
    return results


def bundle_of(target: str) -> str:
    return "MacExplorerTests" if target == "AppTests" else target


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--xcresult", action="append", required=True,
                        help="test result bundle (or its xcresulttool JSON export); later ones override earlier results per test case")
    parser.add_argument("--audit", default=str(ROOT / "build/audit"))
    parser.add_argument("--check", default=str(ROOT / "CHECK.md"))
    parser.add_argument("--write", action="store_true", help="write CHECK.md (default: dry run)")
    parser.add_argument("--verbose", action="store_true", help="list every feature that stays unticked with its reason")
    arguments = parser.parse_args()

    verdicts = latest_verdicts(Path(arguments.audit))
    first = case_results(arguments.xcresult[0])
    cases = dict(first)
    for later in arguments.xcresult[1:]:
        cases.update(case_results(later))
    combined = suite_results(cases)
    recovered = sorted(f"{bundle}/{identifier}" for (bundle, identifier), value in first.items()
                       if value == "Failed" and cases[(bundle, identifier)] in PASSING)
    still_failing = sorted(f"{bundle}/{identifier}" for (bundle, identifier), value in cases.items() if value == "Failed")

    check_path = Path(arguments.check)
    lines = check_path.read_text(encoding="utf-8").split("\n")

    # Sections: ID → line indices of its boxes, suite references, known limitation.
    sections = {}
    cross_references = {}
    current = None
    in_gates = False
    for index, line in enumerate(lines):
        if line.startswith("## "):
            in_gates = line.startswith("## 0.")
            current = None
            continue
        match = SECTION.match(line)
        if match and not in_gates:
            current = match.group(1)
            sections[current] = {"boxes": [], "suites": [], "limited": False}
            continue
        if line.startswith("### "):
            current = None
            continue
        match = CROSS_REFERENCE.match(line)
        if match and not in_gates:
            cross_references[match.group(2)] = (index, re.findall(ID, match.group(3)))
            continue
        if current is None:
            continue
        if line.startswith("- ["):
            sections[current]["boxes"].append(index)
            if "Verified by" in line:
                sections[current]["suites"] += [f"{target}/{suite}" for target, suite in SUITE.findall(line)]
        elif line.startswith("- *Known limitation"):
            sections[current]["limited"] = True

    # Stale suite names that scripts/traceability.swift tolerates (they never run).
    allow_list = ROOT / "scripts/verified-by-allowlist.txt"
    missing = {line.strip() for line in allow_list.read_text(encoding="utf-8").splitlines()
               if line.strip() and not line.startswith("#")} if allow_list.exists() else set()
    reasons = Counter()
    unticked = defaultdict(list)
    ticked_sections = 0
    ticked_boxes = 0
    manual_boxes = 0
    for identifier, section in sections.items():
        verdict, source = verdicts.get(identifier, ("no audit verdict", ""))
        reason = None
        if verdict != "DONE":
            reason = f"latest audit verdict {verdict}"
        elif section["limited"]:
            reason = "known limitation"
        elif not section["suites"]:
            # A section without suites (a not-applicable entry proven by the documentation, a
            # catalog check) relies on the audit alone, unless a manual procedure verifies it.
            if any(MANUAL.search(lines[index]) for index in section["boxes"]):
                reason = "verified only by a manual procedure"
        else:
            states = {suite: combined.get((bundle_of(suite.split("/")[0]), suite.split("/")[1]),
                                          "missing (allow-listed)" if suite in missing else "did not run")
                      for suite in section["suites"]}
            bad = {suite: state for suite, state in states.items() if state != "passed"}
            if bad:
                kinds = sorted(set(bad.values()))
                reason = "suite " + "/".join(kinds) + ": " + ", ".join(sorted(bad))
        if reason:
            reasons[reason.split(":")[0]] += 1
            unticked[reason.split(":")[0]].append(f"{identifier} ({reason}{'; ' + source if source else ''})")
            continue
        ticked_sections += 1
        for index in section["boxes"]:
            if MANUAL.search(lines[index]):
                manual_boxes += 1
                continue
            if lines[index].startswith("- [ ]"):
                lines[index] = "- [x]" + lines[index][5:]
                ticked_boxes += 1

    def complete(identifier, seen):
        if identifier in sections:
            boxes = sections[identifier]["boxes"]
            return bool(boxes) and all(lines[index].startswith("- [x]") for index in boxes)
        if identifier in cross_references and identifier not in seen:
            targets = cross_references[identifier][1]
            return bool(targets) and all(complete(target, seen | {identifier}) for target in targets)
        return False

    ticked_references = 0
    for identifier, (index, targets) in cross_references.items():
        if lines[index].startswith("- [ ]") and targets and all(complete(target, {identifier}) for target in targets):
            lines[index] = "- [x]" + lines[index][5:]
            ticked_references += 1

    print(f"Audit verdicts: {Counter(verdict for verdict, _ in verdicts.values())}")
    print(f"Suites in the test results: {sum(1 for v in combined.values() if v == 'passed')} passed, "
          f"{sum(1 for v in combined.values() if v == 'failed')} failed, {sum(1 for v in combined.values() if v == 'skipped')} skipped")
    print(f"Test cases: {len(cases)}, {sum(1 for v in cases.values() if v in PASSING)} passed (incl. expected failures), "
          f"{len(still_failing)} failed, {sum(1 for v in cases.values() if v == 'Skipped')} skipped")
    if recovered:
        print(f"Failed in the first result, passed in a later one: {', '.join(recovered)}")
    if still_failing:
        print(f"Still failing: {', '.join(still_failing)}")
    print(f"Feature sections: {ticked_sections}/{len(sections)} proven; {ticked_boxes} criteria ticked, "
          f"{manual_boxes} manual criteria left unticked (docs/RELEASING.md, Checklist)")
    for reason, count in reasons.most_common():
        print(f"  unticked: {count} × {reason}")
        if arguments.verbose:
            for entry in unticked[reason]:
                print(f"    {entry}")
    print(f"Cross-references ticked: {ticked_references}/{len(cross_references)}")
    if arguments.write:
        check_path.write_text("\n".join(lines), encoding="utf-8")
        print(f"✓ Wrote {check_path.relative_to(ROOT) if check_path.is_relative_to(ROOT) else check_path}")
    else:
        print("(dry run; pass --write to update CHECK.md)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
