import Foundation
import Testing

/// A11Y-G136, PLAN.md §12.2: the test suites that CHECK.md names in its "Verified by:" lines
/// exist and run in the default test plan of `make test`, so that removing one of them (its source
/// file, its declaration or its entry in the test plan) fails the test run. The same rule runs in
/// `swift scripts/traceability.swift --suites` before `make test`; this suite makes it part of
/// every xcodebuild test run of the packages as well.
struct TraceabilityTests {
    // MARK: Repository

    /// The A11Y-G136 list (the accessibility unit and UI test suites): every suite is declared in
    /// its own test target and runs in the default test plan.
    @Test(.enabled(if: RepositoryCatalogs.isAvailable, "the repository checkout is available"))
    func theAccessibilitySuitesOfA11YG136ExistInTheirTargetsAndRun() throws {
        let repository = try SuiteTraceability.Repository()
        let listed = repository.accessibilitySuites
        #expect(listed.count >= 15, "the A11Y-G136 entry of docs/plan/features/10-a11y.md lists \(listed.count) suites")
        for name in ["AppTests/LabelInNameE2ETests", "AppTests/LastItemVisibleE2ETests", "AppTests/TargetSizeE2ETests",
                     "AppTests/AccessibilityAuditE2ETests", "AppTests/KeyboardOnlyE2ETests", "ExplorerCoreTests/ItemSpeechFormatterTests"] {
            #expect(listed.contains { $0.description == name }, "\(name) is part of the A11Y-G136 list")
        }
        let problems = SuiteTraceability.problems(
            references: Dictionary(uniqueKeysWithValues: listed.map { ($0, [Int]()) }),
            declared: repository.declaredTypes, plan: repository.plan, allowList: repository.allowList, matching: .ownTarget
        )
        #expect(problems.isEmpty, "\(problems)")
        let missing = listed.filter { !(repository.declaredTypes[$0.target]?.contains($0.suite) ?? false) }
        #expect(missing.allSatisfy { repository.allowList.contains($0.description) },
                "only a suite that the CHECK.md owner allow-listed as missing may be absent: \(missing)")
        #expect(listed.count - missing.count >= 14)
        // The checklist names this suite as the check of A11Y-G136.
        #expect(repository.checkSection("A11Y-G136").contains("ExplorerCoreTests/TraceabilityTests"))
    }

    /// Every suite named in a CHECK.md "Verified by:" line exists in the test sources and runs in
    /// the default test plan, unless scripts/verified-by-allowlist.txt lists it as known missing.
    @Test(.enabled(if: RepositoryCatalogs.isAvailable, "the repository checkout is available"))
    func everyVerifiedBySuiteOfTheChecklistExistsAndRuns() throws {
        let repository = try SuiteTraceability.Repository()
        let references = SuiteTraceability.verifiedByReferences(in: repository.checklist)
        #expect(references.count >= 400, "CHECK.md names \(references.count) suites")
        let problems = SuiteTraceability.problems(
            references: references, declared: repository.declaredTypes, plan: repository.plan, allowList: repository.allowList, matching: .anyTarget
        )
        #expect(problems.isEmpty, "\(problems.prefix(20))")
        #expect(repository.declaredTypes["ExplorerCoreTests"]?.contains("TraceabilityTests") == true)
    }

    // MARK: Seeded inputs

    private static let checklist = """
    ### A11Y-G136 · Accessibility unit and UI tests in CI (P0)
    - [ ] Verified by: `make test` in CI, ExplorerCoreTests/TraceabilityTests.

    ### X-1 · Example (P1)
    - [ ] The labels are right.
    - [ ] Verified by: AppTests/LabelInNameE2ETests, ExplorerModelTests/AnnouncementCenterTests (fake clock), manual: VoiceOver
    """

    private static let plan = """
    {"testTargets": [
      {"target": {"name": "MacExplorerTests"}},
      {"target": {"name": "ExplorerCoreTests"}},
      {"target": {"name": "ExplorerModelTests"}}
    ]}
    """

    private static let declared: [String: Set<String>] = [
        "AppTests": ["LabelInNameE2ETests"],
        "ExplorerCoreTests": ["TraceabilityTests"],
        "ExplorerModelTests": ["AnnouncementCenterTests"],
    ]

    private func problems(
        checklist: String = Self.checklist,
        declared: [String: Set<String>] = Self.declared,
        plan: String = Self.plan,
        allowList: String = "",
        matching: SuiteTraceability.Matching = .anyTarget
    ) throws -> [String] {
        SuiteTraceability.problems(
            references: SuiteTraceability.verifiedByReferences(in: checklist), declared: declared,
            plan: try SuiteTraceability.TestPlan(json: Data(plan.utf8)), allowList: SuiteTraceability.allowList(from: allowList), matching: matching
        )
    }

    @Test func referencesAreReadFromVerifiedByLinesOnly() {
        let references = SuiteTraceability.verifiedByReferences(in: Self.checklist + "\n- [ ] The ExplorerCoreTests/NotAReferenceTests text.")
        #expect(references.keys.map(\.description).sorted() == [
            "AppTests/LabelInNameE2ETests", "ExplorerCoreTests/TraceabilityTests", "ExplorerModelTests/AnnouncementCenterTests",
        ])
        #expect(references[SuiteTraceability.Reference(target: "AppTests", suite: "LabelInNameE2ETests")] == [6])
        #expect(SuiteTraceability.Reference(target: "AppTests", suite: "X").planTarget == "MacExplorerTests")
        #expect(SuiteTraceability.Reference(target: "ExplorerCoreTests", suite: "X").planTarget == "ExplorerCoreTests")
    }

    @Test func aCompleteRepositoryHasNoProblems() throws {
        #expect(try problems().isEmpty)
        #expect(try problems(matching: .ownTarget).isEmpty)
    }

    /// Removing a suite (its file or its declaration) fails the check and names the suite and the
    /// checklist line.
    @Test func removingASuiteFailsTheCheck() throws {
        var declared = Self.declared
        declared["AppTests"] = []
        let found = try problems(declared: declared)
        #expect(found.count == 1)
        #expect(found.first?.contains("AppTests/LabelInNameE2ETests") == true)
        #expect(found.first?.contains("line 6") == true)
        // Allow-listed as known missing: tolerated.
        #expect(try problems(declared: declared, allowList: "# known\nAppTests/LabelInNameE2ETests\n").isEmpty)
    }

    /// A suite declared only in another target is found by the CHECK.md rule but not by the
    /// stricter A11Y-G136 rule.
    @Test func theOwnTargetRuleRequiresTheNamedTarget() throws {
        var declared = Self.declared
        declared["ExplorerModelTests"] = []
        declared["ExplorerCoreTests"]?.insert("AnnouncementCenterTests")
        #expect(try problems(declared: declared).isEmpty)
        let strict = try problems(declared: declared, matching: .ownTarget)
        #expect(strict.count == 1)
        #expect(strict.first?.contains("ExplorerModelTests/AnnouncementCenterTests") == true)
    }

    /// Taking a suite out of the test plan (target missing or disabled, suite skipped, not
    /// selected) fails the check.
    @Test func removingASuiteFromTheTestPlanFailsTheCheck() throws {
        let withoutModel = #"{"testTargets": [{"target": {"name": "MacExplorerTests"}}, {"target": {"name": "ExplorerCoreTests"}}]}"#
        #expect(try problems(plan: withoutModel).contains { $0.contains("ExplorerModelTests/AnnouncementCenterTests") && $0.contains("not in the test plan") })
        let disabled = Self.plan.replacingOccurrences(of: #"{"target": {"name": "ExplorerModelTests"}}"#,
                                                      with: #"{"enabled": false, "target": {"name": "ExplorerModelTests"}}"#)
        #expect(try problems(plan: disabled).contains { $0.contains("disabled") })
        let skipped = Self.plan.replacingOccurrences(of: #"{"target": {"name": "MacExplorerTests"}}"#,
                                                     with: #"{"skippedTests": ["LabelInNameE2ETests"], "target": {"name": "MacExplorerTests"}}"#)
        #expect(try problems(plan: skipped).contains { $0.contains("AppTests/LabelInNameE2ETests") && $0.contains("skipped") })
        let skippedFunction = Self.plan.replacingOccurrences(of: #"{"target": {"name": "MacExplorerTests"}}"#,
                                                             with: #"{"skippedTests": ["LabelInNameE2ETests/testOne()"], "target": {"name": "MacExplorerTests"}}"#)
        #expect(try problems(plan: skippedFunction).isEmpty, "a skipped test function leaves the suite running")
        let selected = Self.plan.replacingOccurrences(of: #"{"target": {"name": "ExplorerCoreTests"}}"#,
                                                      with: #"{"selectedTests": ["OtherTests"], "target": {"name": "ExplorerCoreTests"}}"#)
        #expect(try problems(plan: selected).contains { $0.contains("ExplorerCoreTests/TraceabilityTests") && $0.contains("selectedTests") })
    }

    @Test func declarationsIgnoreComments() {
        let source = """
        // struct CommentedOutTests {}
        /// A doc comment naming class DocTests.
        struct RealTests { // enum TrailingTests
            @Suite("Name") final class NestedTests {}
            let text = "// struct InStringTests"
        }
        extension RealTests { actor ActorTests {} }
        """
        #expect(SuiteTraceability.declaredTypes(in: source) == ["RealTests", "NestedTests", "ActorTests"])
    }
}

/// The suite traceability rule of A11Y-G136 and PLAN.md §12.2 on given inputs.
enum SuiteTraceability {
    /// A `<TestTarget>/<Suite>` reference of CHECK.md ("AppTests/LabelInNameE2ETests").
    struct Reference: Hashable, Comparable, CustomStringConvertible {
        var target: String
        var suite: String

        var description: String { "\(target)/\(suite)" }

        /// The name of the target in the test plan (`AppTests` is the app's `MacExplorerTests`).
        var planTarget: String { target == "AppTests" ? "MacExplorerTests" : target }

        static func < (lhs: Reference, rhs: Reference) -> Bool { lhs.description < rhs.description }
    }

    /// Where a suite has to be declared.
    enum Matching {
        /// In any test target (the rule of `scripts/traceability.swift --suites`).
        case anyTarget
        /// In the test target the reference names.
        case ownTarget
    }

    private static let referencePattern = #"\b([A-Z][A-Za-z]*Tests)/([A-Za-z_][A-Za-z0-9_]*)"#
    private static let declarationPattern = #"\b(?:struct|class|enum|actor)\s+([A-Za-z_][A-Za-z0-9_]*)"#

    /// The `Target/Suite` references in `text`, in order.
    static func references(in text: String) -> [Reference] {
        guard let expression = try? NSRegularExpression(pattern: referencePattern) else { return [] }
        return expression.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            guard let target = Range(match.range(at: 1), in: text), let suite = Range(match.range(at: 2), in: text) else { return nil }
            return Reference(target: String(text[target]), suite: String(text[suite]))
        }
    }

    /// The references of the "Verified by" lines of a checklist with their (1-based) line numbers.
    static func verifiedByReferences(in checklist: String) -> [Reference: [Int]] {
        var result: [Reference: [Int]] = [:]
        for (index, line) in checklist.components(separatedBy: "\n").enumerated() where line.contains("Verified by") {
            for reference in references(in: line) { result[reference, default: []].append(index + 1) }
        }
        return result
    }

    /// The types (struct, class, enum, actor) declared in Swift source, comments and string
    /// literals left out.
    static func declaredTypes(in source: String) -> Set<String> {
        guard let expression = try? NSRegularExpression(pattern: declarationPattern) else { return [] }
        var names = Set<String>()
        for rawLine in source.components(separatedBy: "\n") {
            let line = codeOnly(rawLine)
            for match in expression.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
                if let name = Range(match.range(at: 1), in: line) { names.insert(String(line[name])) }
            }
        }
        return names
    }

    /// A line without its `//` comment and with string literal contents blanked.
    private static func codeOnly(_ line: String) -> String {
        var result = ""
        var inString = false, escaped = false, previous: Character = " "
        for character in line {
            if inString {
                if escaped { escaped = false } else if character == "\\" { escaped = true } else if character == "\"" { inString = false; result.append(character) }
            } else if character == "\"" {
                inString = true
                result.append(character)
            } else if character == "/", previous == "/" {
                result.removeLast()
                return result
            } else {
                result.append(character)
            }
            previous = inString ? " " : character
        }
        return result
    }

    /// The entries of scripts/verified-by-allowlist.txt (comments and blank lines left out).
    static func allowList(from text: String) -> Set<String> {
        Set(text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") })
    }

    /// The parts of an `.xctestplan` the rule reads.
    struct TestPlan {
        struct Target {
            var isEnabled: Bool
            var skippedTests: [String]
            var selectedTests: [String]?
        }

        var targets: [String: Target] = [:]

        init(json: Data) throws {
            guard let plan = try JSONSerialization.jsonObject(with: json) as? [String: Any],
                  let entries = plan["testTargets"] as? [[String: Any]] else {
                throw CocoaError(.propertyListReadCorrupt)
            }
            for entry in entries {
                guard let target = entry["target"] as? [String: Any], let name = target["name"] as? String else { continue }
                targets[name] = Target(
                    isEnabled: (entry["enabled"] as? Bool) ?? true,
                    skippedTests: (entry["skippedTests"] as? [String]) ?? [],
                    selectedTests: entry["selectedTests"] as? [String]
                )
            }
        }

        /// The suite names of a plan entry ("Outer/InnerTests" → both; a trailing test function
        /// such as "testOpens()" is dropped).
        static func suiteComponents(of entry: String) -> [String] {
            var components = entry.split(separator: "/").map(String.init)
            if let last = components.last, last.contains("(") { components.removeLast() }
            return components
        }
    }

    /// Every problem of `references`: a suite that is not declared (unless allow-listed as known
    /// missing), or one whose target the test plan does not run, disables, skips or does not
    /// select.
    static func problems(
        references: [Reference: [Int]],
        declared: [String: Set<String>],
        plan: TestPlan,
        allowList: Set<String>,
        matching: Matching
    ) -> [String] {
        let everywhere = declared.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        var problems: [String] = []
        for reference in references.keys.sorted() {
            let lines = references[reference] ?? []
            let place = lines.isEmpty ? "" : " (CHECK.md " + (lines.count == 1 ? "line " : "lines ") + lines.map(String.init).joined(separator: ", ") + ")"
            let exists = switch matching {
            case .anyTarget: everywhere.contains(reference.suite)
            case .ownTarget: declared[reference.target]?.contains(reference.suite) ?? false
            }
            guard exists else {
                if !allowList.contains(reference.description) {
                    problems.append("\(reference)\(place): no suite \(reference.suite) is declared in \(matching == .ownTarget ? reference.target : "the test sources")")
                }
                continue
            }
            guard let target = plan.targets[reference.planTarget] else {
                problems.append("\(reference)\(place): its target \(reference.planTarget) is not in the test plan")
                continue
            }
            if !target.isEnabled { problems.append("\(reference)\(place): its target \(reference.planTarget) is disabled in the test plan") }
            if target.skippedTests.contains(where: { !$0.hasSuffix(")") && TestPlan.suiteComponents(of: $0).last == reference.suite }) {
                problems.append("\(reference)\(place): skipped by the test plan")
            }
            if let selected = target.selectedTests, !selected.contains(where: { TestPlan.suiteComponents(of: $0).contains(reference.suite) }) {
                problems.append("\(reference)\(place): not among the selectedTests of \(reference.planTarget)")
            }
        }
        return problems
    }

    /// The checklist, the specification, the test sources, the allow-list and the default test
    /// plan of the repository checkout.
    struct Repository {
        let root = RepositoryCatalogs.root
        let checklist: String
        let accessibilitySpecification: String
        let allowList: Set<String>
        let plan: TestPlan
        /// Test target name ("ExplorerCoreTests", "AppTests") → the types its sources declare.
        let declaredTypes: [String: Set<String>]

        init() throws {
            checklist = try String(contentsOf: root.appendingPathComponent("CHECK.md"), encoding: .utf8)
            accessibilitySpecification = try String(contentsOf: root.appendingPathComponent("docs/plan/features/10-a11y.md"), encoding: .utf8)
            allowList = SuiteTraceability.allowList(
                from: (try? String(contentsOf: root.appendingPathComponent("scripts/verified-by-allowlist.txt"), encoding: .utf8)) ?? ""
            )
            plan = try TestPlan(json: Data(contentsOf: root.appendingPathComponent("AppTests/TestPlans/MacExplorer.xctestplan")))
            var targets: [String: URL] = ["AppTests": root.appendingPathComponent("AppTests")]
            let packages = root.appendingPathComponent("Packages")
            for package in try FileManager.default.contentsOfDirectory(atPath: packages.path) {
                let tests = packages.appendingPathComponent(package).appendingPathComponent("Tests")
                for target in (try? FileManager.default.contentsOfDirectory(atPath: tests.path)) ?? [] where target.hasSuffix("Tests") {
                    targets[target] = tests.appendingPathComponent(target)
                }
            }
            var declared: [String: Set<String>] = [:]
            for (name, directory) in targets {
                var types = Set<String>()
                let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)
                while let url = enumerator?.nextObject() as? URL {
                    // Build products inside the target folder are left out (relative path: the
                    // checkout itself may lie below a build folder, like a work-package copy).
                    let path = String(url.path.dropFirst(directory.path.count))
                    guard url.pathExtension == "swift", !path.contains("/.build/"), !path.contains("/build/") else { continue }
                    types.formUnion(SuiteTraceability.declaredTypes(in: try String(contentsOf: url, encoding: .utf8)))
                }
                declared[name] = types
            }
            declaredTypes = declared
        }

        /// The suites the A11Y-G136 entry of the specification lists.
        var accessibilitySuites: [Reference] {
            let lines = accessibilitySpecification.components(separatedBy: "\n")
            guard let start = lines.firstIndex(where: { $0.hasPrefix("**A11Y-G136 ") }) else { return [] }
            let entry = lines[start...].prefix { !$0.hasPrefix("- Notes") }.joined(separator: "\n")
            var seen = Set<Reference>()
            return SuiteTraceability.references(in: entry).filter { seen.insert($0).inserted }
        }

        /// The checklist section of a feature ID, up to the next heading.
        func checkSection(_ id: String) -> String {
            let lines = checklist.components(separatedBy: "\n")
            guard let start = lines.firstIndex(where: { $0.hasPrefix("### \(id) ") }) else { return "" }
            return ([lines[start]] + lines[(start + 1)...].prefix { !$0.hasPrefix("### ") }).joined(separator: "\n")
        }
    }
}
