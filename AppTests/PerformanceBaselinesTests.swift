import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// VIEWS-G286: the committed baselines of the CI machine are readable and keyed like the
    /// budget checks, so a regression on that machine fails even within the absolute budgets.
    @Suite(.timeLimit(.minutes(1))) struct PerformanceBaselinesTests {
        @Test func theCommittedBaselinesAreReadableAndKeyedByCheck() throws {
            let data = try Data(contentsOf: PerformanceBaselines.committedURL)
            let document = try JSONDecoder().decode(PerformanceBaselines.Document.self, from: data)
            #expect(!document.machines.isEmpty, "baselines for at least one machine are committed")
            for (machine, checks) in document.machines {
                #expect(machine.hasSuffix(" Debug") || machine.hasSuffix(" Release"), "\(machine) names the build configuration")
                #expect(checks.count >= 20, "\(machine) has the baselines of the Performance plan's checks (\(checks.count))")
                for (check, value) in checks {
                    #expect(value >= 0, "\(machine) \(check)")
                    #expect(PerformanceBaselines.key(for: check) == check, "\(check) is a key without measured details")
                }
            }
        }

        @Test func onlyThePerformancePlanComparesWithTheBaselines() {
            let environment = ProcessInfo.processInfo.environment
            let inPlan = environment["MACEXPLORER_PERF_TOLERANCE"] != nil || environment["MACEXPLORER_PERF_BASELINES"] == "1"
            #expect(PerformanceBaselines.comparesWithBaselines == inPlan)
            if !inPlan { #expect(PerformanceBaselines.baseline(for: "cold launch") == nil, "the default plan checks the absolute budgets only") }
        }

        /// The Performance plan runs its tests: Swift Testing ignores a test plan's
        /// `selectedTests` (the plan then runs nothing), so every target selects its performance
        /// tests by tag, and every configuration sets the plan's variables itself (a
        /// configuration's environment replaces that of `defaultOptions`).
        @Test func thePerformancePlanSelectsByTagAndEveryConfigurationIsThePlan() throws {
            let url = PerformanceBaselines.repository.appending(components: "AppTests", "TestPlans", "Performance.xctestplan")
            let plan = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
            let targets = try #require(plan["testTargets"] as? [[String: Any]])
            #expect(targets.count >= 4)
            for target in targets {
                let name = (target["target"] as? [String: Any])?["name"] as? String ?? "?"
                #expect(target["selectedTests"] == nil, "\(name) selects no tests by identifier (Swift Testing ignores them)")
                let tags = (target["selectedTags"] as? [String: Any])?["tags"] as? [String] ?? []
                #expect(!tags.isEmpty, "\(name) selects its performance tests by tag")
                if name == "MacExplorerTests" { #expect(tags == [".performance"], "the app's budget tests carry Tag.performance") }
            }
            let configurations = try #require(plan["configurations"] as? [[String: Any]])
            #expect(Set(configurations.compactMap { $0["name"] as? String }) == ["Reference machine", "Other machines"])
            for configuration in configurations {
                let entries = ((configuration["options"] as? [String: Any])?["environmentVariableEntries"] as? [[String: String]]) ?? []
                let environment = Dictionary(entries.compactMap { entry in entry["key"].map { ($0, entry["value"] ?? "") } }) { first, _ in first }
                let name = configuration["name"] as? String ?? "?"
                #expect(environment["MACEXPLORER_PERF_PLAN"] == "1", "\(name) runs as the Performance plan")
                #expect(environment["MACEXPLORER_LARGE_UI_FIXTURES"] == "1", "\(name) builds the large UI fixtures")
                #expect(environment["MACEXPLORER_PERF_TOLERANCE"] != nil, "\(name) sets its tolerance")
            }
        }

        /// The reference machine has baselines for the Debug build of the tests (`make test`) and
        /// for the Release-like Performance configuration the plan runs in, with the same checks.
        @Test func theReferenceMachineHasBaselinesForBothBuilds() throws {
            let data = try Data(contentsOf: PerformanceBaselines.committedURL)
            let document = try JSONDecoder().decode(PerformanceBaselines.Document.self, from: data)
            let models = Set(document.machines.keys.map { $0.replacingOccurrences(of: " Debug", with: "").replacingOccurrences(of: " Release", with: "") })
            for model in models {
                let debug = try #require(document.machines[model + " Debug"], "\(model) has Debug baselines")
                let release = try #require(document.machines[model + " Release"], "\(model) has Release baselines")
                for check in ["100 000 items: re-sorted by Date modified", "100 000 items: grouped by Date modified",
                              "1 000 changes in 100 000 items: applied after the last change", "20 windows × 20 tabs restored: first frames of every window"] {
                    #expect(debug[check] != nil, "\(model) Debug: \(check)")
                    #expect(release[check] != nil, "\(model) Release: \(check)")
                }
            }
        }

        @Test func keysDropTheMeasuredDetails() {
            #expect(PerformanceBaselines.key(for: "cold launch (runs: [623.3, 586.8])") == "cold launch")
            #expect(PerformanceBaselines.key(for: "Details, 10 000 rows: hitch ratio in ms/s (0 hitches, worst 52 ms)") == "Details, 10 000 rows: hitch ratio in ms/s")
            #expect(PerformanceBaselines.key(for: "100 000 items: first accessibilityChildren()") == "100 000 items: first accessibilityChildren()")
            #expect(PerformanceBaselines.key(for: "WindowOpen with a spare (⌘N)") == "WindowOpen with a spare")
        }
    }
}
