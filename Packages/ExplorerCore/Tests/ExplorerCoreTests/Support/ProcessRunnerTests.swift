import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCore

@Suite(.timeLimit(.minutes(3)))
struct ProcessRunnerTests {
    private let runner = ProcessRunner()

    @Test func collectsOutputAndStatus() async throws {
        let result = try await runner.run(ProcessRequest(executable: URL(fileURLWithPath: "/bin/echo"), arguments: ["hello", "wörld"]))
        #expect(result.succeeded)
        #expect(result.standardOutputText == "hello wörld\n")
    }

    @Test func reportsNonZeroExitStatusAndStandardError() async throws {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "echo oops >&2; exit 3"])
        let result = try await runner.run(request)
        #expect(result.exitStatus == 3)
        #expect(result.standardErrorText == "oops\n")
        #expect(throws: ExplorerError.self) { try result.checked(tool: "sh") }
    }

    @Test func passesStandardInputWithoutArguments() async throws {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/bin/cat"), standardInput: Data("secret".utf8))
        let result = try await runner.run(request)
        #expect(result.standardOutputText == "secret")
    }

    @Test func usesMinimalEnvironmentPlusExtras() async throws {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/env"), environment: ["MX_TEST": "1"])
        let lines = try await runner.run(request).standardOutputText.split(separator: "\n").map(String.init)
        #expect(lines.contains("MX_TEST=1"))
        #expect(lines.contains("PATH=/usr/bin:/bin:/usr/sbin:/sbin"))
        #expect(!lines.contains { $0.hasPrefix("DYLD_") })
    }

    @Test func rejectsRelativeToolPaths() async {
        await #expect(throws: ExplorerError.self) {
            _ = try await runner.run(ProcessRequest(executable: URL(string: "tar")!))
        }
    }

    /// The tool runs for two minutes unless it is terminated; the bound leaves room for a machine
    /// under heavy load (process launch and termination took over 10 s with a load average of 40)
    /// and is still far below the run time.
    private static let toolRunTime = "120"
    private static let terminationBound: Duration = .seconds(60)

    @Test func timesOut() async {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: [Self.toolRunTime], timeout: .milliseconds(200),
                                     terminationGracePeriod: .milliseconds(200))
        let start = ContinuousClock.now
        await #expect(throws: ExplorerError.self) { _ = try await runner.run(request) }
        #expect(ContinuousClock.now - start < Self.terminationBound) // far below the run time: the tool was terminated
    }

    @Test func cancellationTerminatesTheTool() async throws {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/bin/sleep"), arguments: [Self.toolRunTime], timeout: nil,
                                     terminationGracePeriod: .milliseconds(200))
        let start = ContinuousClock.now
        let task = Task { try await runner.run(request) }
        try await Task.sleep(for: .milliseconds(150))
        task.cancel()
        let result = await task.result
        #expect(throws: ExplorerError.self) { try result.get() }
        #expect(ContinuousClock.now - start < Self.terminationBound) // far below the run time: the tool was terminated
    }

    @Test func streamsLargeOutputCompletely() async throws {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/bin/sh"), arguments: ["-c", "yes line | head -n 200000"])
        let result = try await runner.run(request)
        #expect(result.standardOutput.count == 200_000 * 5)
    }
}
