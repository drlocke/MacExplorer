// Traceability between the research inventory, the feature specification and the acceptance
// checklist.
//
//   swift scripts/traceability.swift                 coverage check (exit 1 on gaps)
//   swift scripts/traceability.swift --status        acceptance progress per area and priority
//   swift scripts/traceability.swift --index         prints the feature index (Markdown) per area
//   swift scripts/traceability.swift --by-package    prints the features grouped by owner package
//   swift scripts/traceability.swift --suites        only the test-suite checks below (part of make test)
//
// Sources:
//   docs/research/*.md          feature IDs defined by the research (NAV-001, OPS-G012, …)
//   docs/plan/features/*.md     specification entries: **ID · Name** — `P0` · `full` · owner: Pkg(Component)
//                               or cross-references:   **ID · Name** → specified in …
//   CHECK.md                    checklist sections "### ID · Name (P0)" or "- [ ] ID → see …"
//
// Test suites (A11Y-G136, PLAN.md §12.2, CHECK.md G-02): every suite named in a CHECK.md
// "Verified by:" line (`ExplorerCoreTests/LocationHierarchyTests`, `AppTests/LabelInNameE2ETests`)
// must be declared as a struct, class, enum or actor of that name in the test target it names
// (Packages/<Package>/Tests/<Target> or AppTests; a suite of another target is reported with the
// target that declares it), and the default test plan (AppTests/TestPlans/MacExplorer.xctestplan, the plan of
// `make test`) must run it: its test target is in the plan and enabled, it is not in
// `skippedTests`, and when the target uses `selectedTests` the suite is one of them (a selection
// by an enclosing suite is not resolved). Every missing suite is reported at once. References
// that are known to be stale are listed in scripts/verified-by-allowlist.txt, which the CHECK.md
// owner shrinks to zero; allow-list entries that no longer apply are reported as warnings.
import Foundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let arguments = Set(CommandLine.arguments.dropFirst())
let idPattern = #"[A-Z][A-Z0-9]+-G?[0-9]+[a-z]?"#

func read(_ path: String) -> String {
    (try? String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)) ?? ""
}

func files(in directory: String) -> [String] {
    let url = root.appendingPathComponent(directory)
    let names = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
    return names.filter { $0.hasSuffix(".md") }.sorted().map { "\(directory)/\($0)" }
}

func matches(_ pattern: String, in text: String) -> [[String]] {
    let regex = try! NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines])
    let range = NSRange(text.startIndex..., in: text)
    return regex.matches(in: text, range: range).map { match in
        (0..<match.numberOfRanges).map { index in
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
    }
}

// MARK: - Research IDs

var researchIDs = Set<String>()
for file in files(in: "docs/research") {
    let text = read(file)
    let patterns = [
        #"^#{2,5} *\**("# + idPattern + ")",
        #"^\*\*("# + idPattern + ")",
        #"^- \*\*id:?\*\*:? *`?("# + idPattern + ")",
        #"^\| *`?("# + idPattern + #")`? *\|"#,
    ]
    for pattern in patterns {
        for match in matches(pattern, in: text) { researchIDs.insert(match[1]) }
    }
}

// MARK: - Specification

struct SpecEntry {
    let id: String
    let name: String
    let area: String
    let priority: String
    let feasibility: String
    let owner: String
    let isCrossReference: Bool
}

var spec: [String: SpecEntry] = [:]
var specOrder: [String] = []
var duplicateSpecIDs: [String] = []
for file in files(in: "docs/plan/features") {
    let area = (file as NSString).lastPathComponent.replacingOccurrences(of: ".md", with: "")
    for match in matches(#"^(?:- )?\*\*("# + idPattern + #") · (.+?)\*\*(.*)$"#, in: read(file)) {
        let id = match[1], rest = match[3]
        let isCrossReference = rest.contains("→")
        let priority = matches(#"`(P[012])`"#, in: rest).first?[1] ?? "—"
        let feasibility = matches(#"`(full|partial|n/a)`"#, in: rest).first?[1] ?? "—"
        let owner = matches(#"owner: *([A-Za-z]+)"#, in: rest).first?[1] ?? "—"
        if spec[id] != nil { duplicateSpecIDs.append(id); continue }
        spec[id] = SpecEntry(id: id, name: match[2], area: area, priority: priority, feasibility: feasibility,
                             owner: owner, isCrossReference: isCrossReference)
        specOrder.append(id)
    }
}

// MARK: - Checklist

struct CheckSection {
    var id: String
    var area: String
    var priority: String
    var total = 0
    var done = 0
    var isCrossReference = false
}

var checks: [String: CheckSection] = [:]
var duplicateCheckIDs: [String] = []
let checkText = read("CHECK.md")
var currentArea = "—"
var current: String?
for line in checkText.components(separatedBy: "\n") {
    if line.hasPrefix("## ") { currentArea = String(line.dropFirst(3)); current = nil; continue }
    if let match = matches(#"^### ("# + idPattern + #") · .*\((P[012])\)"#, in: line).first {
        let id = match[1]
        if checks[id] != nil { duplicateCheckIDs.append(id) }
        checks[id] = CheckSection(id: id, area: currentArea, priority: match[2])
        current = id
        continue
    }
    if line.hasPrefix("### ") { current = nil; continue }
    if let match = matches(#"^- \[( |x)\] ("# + idPattern + #") →"#, in: line).first {
        let id = match[2]
        if checks[id] != nil { duplicateCheckIDs.append(id) }
        var section = CheckSection(id: id, area: currentArea, priority: spec[id]?.priority ?? "—")
        section.isCrossReference = true
        section.total = 1
        section.done = match[1] == "x" ? 1 : 0
        checks[id] = section
        continue
    }
    if let id = current, line.hasPrefix("- [") {
        checks[id]?.total += 1
        if line.hasPrefix("- [x]") { checks[id]?.done += 1 }
    }
}

// MARK: - Test suites (A11Y-G136)

/// The result of the test-suite checks.
struct SuiteCheck {
    /// Suites named in CHECK.md that exist.
    var existing = 0
    /// Missing suites tolerated by scripts/verified-by-allowlist.txt.
    var allowListed = 0
    var problems: [String] = []
    var warnings: [String] = []
}

/// The Swift files below `directory` (relative to the repository root), recursively.
func swiftFiles(under directory: String) -> [String] {
    let base = root.appendingPathComponent(directory)
    guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { return [] }
    var result: [String] = []
    for case let url as URL in enumerator where url.pathExtension == "swift" {
        result.append(url.path)
    }
    return result.sorted()
}

/// `line` without a trailing `//` comment (a `//` inside a string literal is kept).
func strippingComment(_ line: String) -> String {
    var inString = false, escaped = false, previous: Character = " "
    var index = line.startIndex
    while index < line.endIndex {
        let character = line[index]
        if inString {
            if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false }
        } else if character == "\"" {
            inString = true
        } else if character == "/", previous == "/" {
            return String(line[..<line.index(before: index)])
        }
        previous = character
        index = line.index(after: index)
    }
    return line
}

/// The names of the types (struct, class, enum, actor) declared in the test sources, per test
/// target: `AppTests` for the AppTests folder, otherwise the folder name below
/// Packages/<Package>/Tests (`ExplorerCoreTests`).
func declaredTestTypes() -> [String: Set<String>] {
    let packages = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent("Packages").path)) ?? []
    var directories: [(target: String, path: String)] = [("AppTests", "AppTests")]
    for package in packages.sorted() {
        let tests = "Packages/\(package)/Tests"
        let targets = (try? FileManager.default.contentsOfDirectory(atPath: root.appendingPathComponent(tests).path)) ?? []
        for target in targets.sorted() where !target.hasPrefix(".") {
            directories.append((target, "\(tests)/\(target)"))
        }
    }
    let declaration = try! NSRegularExpression(pattern: #"\b(?:struct|class|enum|actor)\s+([A-Za-z_][A-Za-z0-9_]*)"#)
    var names: [String: Set<String>] = [:]
    for directory in directories {
        for file in swiftFiles(under: directory.path) {
            let text = (try? String(contentsOfFile: file, encoding: .utf8)) ?? ""
            for rawLine in text.components(separatedBy: "\n") {
                let line = strippingComment(rawLine)
                let range = NSRange(line.startIndex..., in: line)
                for match in declaration.matches(in: line, range: range) {
                    if let name = Range(match.range(at: 1), in: line) { names[directory.target, default: []].insert(String(line[name])) }
                }
            }
        }
    }
    return names
}

/// The suite path components of a test-plan entry ("AppE2E/LabelInNameE2ETests" → both names;
/// a trailing test function such as "testOpens()" is dropped).
func suiteComponents(of entry: String) -> [String] {
    var components = entry.split(separator: "/").map(String.init)
    if let last = components.last, last.contains("(") { components.removeLast() }
    return components
}

/// Checks the suites named in CHECK.md "Verified by:" lines against the test sources and the
/// default test plan.
func checkVerifiedBySuites() -> SuiteCheck {
    var result = SuiteCheck()
    // Every reference with the CHECK.md lines that name it.
    var references: [String: [Int]] = [:]
    for (index, line) in checkText.components(separatedBy: "\n").enumerated() where line.contains("Verified by") {
        for match in matches(#"\b([A-Z][A-Za-z]*Tests)/([A-Za-z_][A-Za-z0-9_]*)"#, in: line) {
            references["\(match[1])/\(match[2])", default: []].append(index + 1)
        }
    }

    let allowListPath = "scripts/verified-by-allowlist.txt"
    let allowList = Set(read(allowListPath).components(separatedBy: "\n")
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty && !$0.hasPrefix("#") })

    // Existence.
    let declared = declaredTestTypes()
    var existing: [String] = []
    for reference in references.keys.sorted() {
        let parts = reference.split(separator: "/").map(String.init)
        let target = parts[0], name = parts[1]
        let numbers = references[reference]!
        let lines = (numbers.count == 1 ? "line " : "lines ") + numbers.map(String.init).joined(separator: ", ")
        if declared[target]?.contains(name) == true {
            existing.append(reference)
            if allowList.contains(reference) {
                result.warnings.append("\(allowListPath): \(reference) exists now; remove it from the allow-list")
            }
        } else if allowList.contains(reference) {
            result.allowListed += 1
        } else {
            let elsewhere = declared.filter { $0.value.contains(name) }.map(\.key).sorted()
            if elsewhere.isEmpty {
                result.problems.append("\(reference): named in a CHECK.md \"Verified by\" line (\(lines)), but no suite \(name) exists in Packages/*/Tests or AppTests")
            } else {
                result.problems.append("\(reference): named in a CHECK.md \"Verified by\" line (\(lines)), but \(name) is declared in \(elsewhere.joined(separator: ", ")), not in \(target); name the target that declares it")
            }
        }
    }
    result.existing = existing.count
    for entry in allowList.subtracting(references.keys).sorted() {
        result.warnings.append("\(allowListPath): \(entry) is no longer named in CHECK.md; remove it from the allow-list")
    }

    // The default test plan of `make test` runs every existing suite.
    let planPath = "AppTests/TestPlans/MacExplorer.xctestplan"
    guard let planData = try? Data(contentsOf: root.appendingPathComponent(planPath)),
          let plan = try? JSONSerialization.jsonObject(with: planData) as? [String: Any],
          let targets = plan["testTargets"] as? [[String: Any]] else {
        result.problems.append("\(planPath): missing or unreadable, so the Verified-by suites cannot be checked against the test plan")
        return result
    }
    var planTargets: [String: [String: Any]] = [:]
    for entry in targets {
        if let target = entry["target"] as? [String: Any], let name = target["name"] as? String { planTargets[name] = entry }
    }
    for reference in existing {
        let parts = reference.split(separator: "/").map(String.init)
        let target = parts[0] == "AppTests" ? "MacExplorerTests" : parts[0], name = parts[1]
        guard let entry = planTargets[target] else {
            result.problems.append("\(reference): its test target \(target) is not in \(planPath), so make test does not run it")
            continue
        }
        if (entry["enabled"] as? Bool) == false {
            result.problems.append("\(reference): its test target \(target) is disabled in \(planPath)")
        }
        // A skipped test function ("Suite/testName()") leaves the rest of the suite running.
        let skipped = (entry["skippedTests"] as? [String]) ?? []
        if skipped.contains(where: { !$0.hasSuffix(")") && suiteComponents(of: $0).last == name }) {
            result.problems.append("\(reference): skipped by \(planPath) (skippedTests)")
        }
        if let selected = entry["selectedTests"] as? [String], !selected.contains(where: { suiteComponents(of: $0).contains(name) }) {
            result.problems.append("\(reference): not among the selectedTests of \(target) in \(planPath)")
        }
    }
    return result
}

if arguments.contains("--suites") {
    let suites = checkVerifiedBySuites()
    for warning in suites.warnings { print("⚠ \(warning)") }
    if suites.problems.isEmpty {
        print("✓ Verified-by suites OK: \(suites.existing) suites named in CHECK.md exist and run in the default test plan (\(suites.allowListed) known missing, scripts/verified-by-allowlist.txt)")
        exit(0)
    }
    for problem in suites.problems { print("✗ \(problem)") }
    print("✗ \(suites.problems.count) Verified-by suite problem(s)")
    exit(1)
}

// MARK: - Output

if arguments.contains("--index") {
    var area = ""
    for id in specOrder {
        guard let entry = spec[id] else { continue }
        if entry.area != area {
            area = entry.area
            print("\n#### \(area)\n\n| ID | Feature | Priority | Feasibility | Owner |\n|---|---|---|---|---|")
        }
        if entry.isCrossReference {
            print("| \(id) | \(entry.name) | → | cross-reference | — |")
        } else {
            print("| \(id) | \(entry.name) | \(entry.priority) | \(entry.feasibility) | \(entry.owner) |")
        }
    }
    exit(0)
}

if arguments.contains("--by-package") {
    let grouped = Dictionary(grouping: specOrder.compactMap { spec[$0] }.filter { !$0.isCrossReference }, by: \.owner)
    for owner in grouped.keys.sorted() {
        let entries = grouped[owner]!
        print("\n### \(owner) (\(entries.count) features)\n\n| ID | Feature | Priority | Area |\n|---|---|---|---|")
        for entry in entries.sorted(by: { ($0.priority, $0.id) < ($1.priority, $1.id) }) {
            print("| \(entry.id) | \(entry.name) | \(entry.priority) | \(entry.area) |")
        }
    }
    exit(0)
}

if arguments.contains("--status") {
    let sections = checks.values.filter { !$0.isCrossReference }
    let byPriority = Dictionary(grouping: sections, by: \.priority)
    print("Acceptance status (feature sections with every box ticked / all feature sections):")
    for priority in byPriority.keys.sorted() {
        let items = byPriority[priority]!
        let complete = items.filter { $0.total > 0 && $0.done == $0.total }.count
        let boxes = items.reduce(0) { $0 + $1.total }, ticked = items.reduce(0) { $0 + $1.done }
        print("  \(priority): \(complete)/\(items.count) features, \(ticked)/\(boxes) criteria")
    }
    let byArea = Dictionary(grouping: sections, by: \.area)
    for area in byArea.keys.sorted() {
        let items = byArea[area]!
        let complete = items.filter { $0.total > 0 && $0.done == $0.total }.count
        print("  \(area): \(complete)/\(items.count)")
    }
    exit(0)
}

var problems: [String] = []
let specIDs = Set(spec.keys)
let checkIDs = Set(checks.keys)
for id in researchIDs.subtracting(specIDs).sorted() { problems.append("\(id): in research, missing from the specification") }
for id in specIDs.subtracting(researchIDs).sorted() { problems.append("\(id): in the specification, not a research ID") }
for id in specIDs.subtracting(checkIDs).sorted() { problems.append("\(id): specified, missing from CHECK.md") }
for id in checkIDs.subtracting(specIDs).sorted() { problems.append("\(id): in CHECK.md, missing from the specification") }
for id in Set(duplicateSpecIDs).sorted() { problems.append("\(id): specified more than once") }
for id in Set(duplicateCheckIDs).sorted() { problems.append("\(id): listed more than once in CHECK.md") }
for entry in spec.values where !entry.isCrossReference && (entry.priority == "—" || (entry.owner == "—" && entry.feasibility != "n/a")) {
    problems.append("\(entry.id): specification entry without priority or owner")
}
for section in checks.values where !section.isCrossReference && section.total == 0 {
    problems.append("\(section.id): checklist section without criteria")
}
let suites = checkVerifiedBySuites()
problems += suites.problems
for warning in suites.warnings { print("⚠ \(warning)") }

let full = spec.values.filter { !$0.isCrossReference }.count
if problems.isEmpty {
    print("✓ Traceability OK: \(researchIDs.count) research IDs, \(full) specified features + \(spec.count - full) cross-references, \(checks.count) checklist entries, \(suites.existing) Verified-by suites (\(suites.allowListed) allow-listed as missing)")
} else {
    for problem in problems { print("✗ \(problem)") }
    print("✗ \(problems.count) traceability problem(s)")
    exit(1)
}
