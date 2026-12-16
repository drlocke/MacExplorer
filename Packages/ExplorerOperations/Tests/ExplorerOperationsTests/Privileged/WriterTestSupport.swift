import ExplorerCore
import Foundation
import Synchronization
@testable import ExplorerOperations

/// An `OperationContext` for the writer job tests: records progress, conflicts, failures and
/// administrator requests, and answers them with scripted handlers.
final class WriterTestContext: OperationContext, Sendable {
    struct State {
        var reports: [OperationProgress] = []
        var conflicts: [FileConflict] = []
        var failures: [OperationFailure] = []
        var administratorRequests: [String] = []
        var checkpoints = 0
        var cancelAfterCheckpoints: Int?
    }

    let jobID = UUID()
    private let state = Mutex(State())
    private let conflictHandler: @Sendable (FileConflict) -> ConflictResolution
    private let recoveryHandler: @Sendable (OperationFailure) -> ErrorRecovery
    private let administratorAllowed: Bool

    init(
        conflicts: @escaping @Sendable (FileConflict) -> ConflictResolution = { _ in .skip },
        recovery: @escaping @Sendable (OperationFailure) -> ErrorRecovery = { _ in .skip },
        administratorAllowed: Bool = true,
        cancelAfterCheckpoints: Int? = nil
    ) {
        conflictHandler = conflicts
        recoveryHandler = recovery
        self.administratorAllowed = administratorAllowed
        state.withLock { $0.cancelAfterCheckpoints = cancelAfterCheckpoints }
    }

    var reports: [OperationProgress] { state.withLock { $0.reports } }
    var conflicts: [FileConflict] { state.withLock { $0.conflicts } }
    var failures: [OperationFailure] { state.withLock { $0.failures } }
    var administratorRequests: [String] { state.withLock { $0.administratorRequests } }
    var checkpoints: Int { state.withLock { $0.checkpoints } }

    func report(_ progress: OperationProgress) {
        state.withLock { $0.reports.append(progress) }
    }

    func checkpoint() async throws {
        let cancel = state.withLock { state -> Bool in
            state.checkpoints += 1
            if let limit = state.cancelAfterCheckpoints { return state.checkpoints > limit }
            return false
        }
        if cancel { throw CancellationError() }
    }

    func resolve(_ conflict: FileConflict) async throws -> ConflictResolution {
        state.withLock { $0.conflicts.append(conflict) }
        let resolution = conflictHandler(conflict)
        if resolution == .cancel { throw CancellationError() }
        return resolution
    }

    func recover(from failure: OperationFailure) async throws -> ErrorRecovery {
        state.withLock { $0.failures.append(failure) }
        return recoveryHandler(failure)
    }

    func performAsAdministrator(_ description: String, _ body: @Sendable () async throws -> Void) async throws {
        state.withLock { $0.administratorRequests.append(description) }
        guard administratorAllowed else { throw ExplorerError(.cancelled) }
        try await body()
    }
}

/// A `ProcessRunning` that runs the real tools and records every request (argument capture).
final class RecordingProcessRunner: ProcessRunning, Sendable {
    private let runner = ProcessRunner()
    private let recorded = Mutex<[ProcessRequest]>([])

    var requests: [ProcessRequest] { recorded.withLock { $0 } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        recorded.withLock { $0.append(request) }
        return try await runner.run(request)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        recorded.withLock { $0.append(request) }
        return runner.stream(request)
    }
}

/// A privileged executor that records requests and runs nothing (or runs them unprivileged).
final class RecordingPrivilegedExecutor: PrivilegedExecuting, Sendable {
    private let recorded = Mutex<[PrivilegedRequest]>([])
    private let runsCommands: Bool
    private let result: String

    init(runsCommands: Bool = false, result: String = "") {
        self.runsCommands = runsCommands
        self.result = result
    }

    var requests: [PrivilegedRequest] { recorded.withLock { $0 } }

    func execute(_ request: PrivilegedRequest) async throws -> String {
        for command in request.commands { try command.validate() }
        recorded.withLock { $0.append(request) }
        guard runsCommands else { return result }
        var output = ""
        for command in request.commands {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: command.executable)
            process.arguments = command.arguments
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = Pipe()
            try process.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            output += String(decoding: data, as: UTF8.self)
            guard process.terminationStatus == 0 else { throw ExplorerError(.processFailed(exitStatus: process.terminationStatus)) }
        }
        return output
    }
}

/// Always confirms (tests of the AppleScript executor in current-user mode).
struct AlwaysConfirming: PrivilegedConfirming {
    func isConfirmed(_ request: PrivilegedRequest) async -> Bool { true }
}

/// Never confirms.
struct NeverConfirming: PrivilegedConfirming {
    func isConfirmed(_ request: PrivilegedRequest) async -> Bool { false }
}

/// Runs a tool synchronously and returns its standard output and status (test oracles:
/// `unzip`, `zipinfo`, `bsdtar`, `ditto`, `ls`).
@discardableResult
func runTool(_ executable: String, _ arguments: [String], in directory: URL? = nil, input: Data? = nil) throws -> (status: Int32, output: String, error: String) {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: executable)
    process.arguments = arguments
    if let directory { process.currentDirectoryURL = directory }
    let output = Pipe()
    let error = Pipe()
    process.standardOutput = output
    process.standardError = error
    let inputPipe = Pipe()
    if input != nil { process.standardInput = inputPipe }
    try process.run()
    if let input {
        inputPipe.fileHandleForWriting.write(input)
        try inputPipe.fileHandleForWriting.close()
    }
    let outputData = output.fileHandleForReading.readDataToEndOfFile()
    let errorData = error.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    return (process.terminationStatus, String(decoding: outputData, as: UTF8.self), String(decoding: errorData, as: UTF8.self))
}

/// Lists the entry names of an archive with bsdtar (`-tf`).
func archiveEntries(_ archive: URL, password: String? = nil) throws -> [String] {
    var arguments = ["-tf", archive.path]
    if let password { arguments = ["--passphrase", password] + arguments }
    let result = try runTool("/usr/bin/tar", arguments)
    guard result.status == 0 else { throw ExplorerError(.processFailed(exitStatus: result.status), underlyingDescription: result.error) }
    return result.output.split(separator: "\n").map(String.init)
}
