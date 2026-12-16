import Foundation
import Synchronization

/// The default `ProcessRunning` implementation: runs command-line tools (bsdtar, ditto, hdiutil,
/// git, diskutil …) with `Foundation.Process`.
///
/// It lives in ExplorerCore (an explicit exception to Core's "no I/O" rule, D-37) because
/// ExplorerFileSystem, ExplorerOperations, ExplorerSystem and ExplorerSearch all run tools and
/// may not import each other. Rules (08-devices §6.8.20):
/// - absolute tool paths only, arguments as an array (never a shell string);
/// - a minimal environment (`PATH=/usr/bin:/bin:/usr/sbin:/sbin`, UTF-8 locale, `HOME`) plus the
///   request's extra variables;
/// - secrets only through standard input;
/// - per-call timeout; task cancellation and timeouts send `SIGTERM`, then `SIGKILL` after the
///   grace period;
/// - pipes are drained on private serial dispatch queues, never on the cooperative pool. Private
///   serial queues overcommit, so a saturated global pool (for example during parallel tests)
///   cannot delay output, timeouts or termination.
public struct ProcessRunner: ProcessRunning {
    /// The environment every tool gets unless the request adds variables.
    public static var minimalEnvironment: [String: String] {
        [
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin",
            "LANG": "en_US.UTF-8",
            "LC_ALL": "en_US.UTF-8",
            "HOME": NSHomeDirectory(),
            "TMPDIR": NSTemporaryDirectory(),
        ]
    }

    /// A runner.
    public init() {}

    /// Runs a tool to completion, collecting its output; see ``ProcessRunning/run(_:)``.
    public func run(_ request: ProcessRequest) async throws -> ProcessResult {
        let (stream, execution) = makeStream(request)
        return try await withTaskCancellationHandler {
            var output = Data()
            var errorOutput = Data()
            var status: Int32 = 0
            var terminatedBySignal = false
            for try await chunk in stream {
                switch chunk {
                case .standardOutput(let data): output.append(data)
                case .standardError(let data): errorOutput.append(data)
                case .exited(let exitStatus, let bySignal):
                    status = exitStatus
                    terminatedBySignal = bySignal
                }
            }
            // A cancelled consumer ends the stream early without an error.
            if Task.isCancelled {
                throw ExplorerError(.cancelled, url: request.executable, itemName: request.executable.lastPathComponent)
            }
            return ProcessResult(exitStatus: status, standardOutput: output, standardError: errorOutput,
                                 wasTerminatedBySignal: terminatedBySignal)
        } onCancel: {
            execution?.stop(reason: .cancelled)
        }
    }

    /// Runs a tool and streams its output; see ``ProcessRunning/stream(_:)``.
    public func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        makeStream(request).stream
    }

    private func makeStream(_ request: ProcessRequest) -> (stream: AsyncThrowingStream<ProcessOutput, any Error>, execution: Execution?) {
        let (stream, continuation) = AsyncThrowingStream.makeStream(of: ProcessOutput.self, throwing: (any Error).self)
        do {
            try request.validate()
        } catch {
            continuation.finish(throwing: error)
            return (stream, nil)
        }
        let execution = Execution(request: request, continuation: continuation)
        continuation.onTermination = { termination in
            if case .cancelled = termination { execution.stop(reason: .cancelled) }
        }
        execution.start()
        return (stream, execution)
    }
}

/// One running tool. Collects completion of stdout, stderr and process termination before the
/// stream finishes, so no output is lost.
private final class Execution: Sendable {
    enum StopReason { case cancelled, timeout }

    private struct State {
        var openStreams = 2
        var terminated: (status: Int32, bySignal: Bool)?
        var stopReason: StopReason?
        var finished = false
    }

    private let request: ProcessRequest
    private let continuation: AsyncThrowingStream<ProcessOutput, any Error>.Continuation
    private let process = Mutex<Process?>(nil)
    private let state = Mutex(State())
    private let outputQueue = DispatchQueue(label: "de.macexplorer.process.stdout")
    private let errorQueue = DispatchQueue(label: "de.macexplorer.process.stderr")
    private let controlQueue = DispatchQueue(label: "de.macexplorer.process.control")

    init(request: ProcessRequest, continuation: AsyncThrowingStream<ProcessOutput, any Error>.Continuation) {
        self.request = request
        self.continuation = continuation
    }

    func start() {
        let process = Process()
        process.executableURL = request.executable
        process.arguments = request.arguments
        var environment = ProcessRunner.minimalEnvironment
        for (key, value) in request.environment ?? [:] { environment[key] = value }
        process.environment = environment
        if let directory = request.currentDirectory { process.currentDirectoryURL = directory }

        let standardOutput = Pipe()
        let standardError = Pipe()
        let standardInput = Pipe()
        process.standardOutput = standardOutput
        process.standardError = standardError
        process.standardInput = request.standardInput == nil ? FileHandle.nullDevice : standardInput

        drain(standardOutput.fileHandleForReading, on: outputQueue) { .standardOutput($0) }
        drain(standardError.fileHandleForReading, on: errorQueue) { .standardError($0) }

        process.terminationHandler = { [self] finished in
            let bySignal = finished.terminationReason == .uncaughtSignal
            state.withLock { $0.terminated = (finished.terminationStatus, bySignal) }
            finishIfComplete()
        }

        do {
            try process.run()
        } catch {
            finish(throwing: ExplorerError(.processFailed(exitStatus: -1), url: request.executable,
                                           itemName: request.executable.lastPathComponent,
                                           underlyingDescription: String(describing: error)))
            return
        }
        self.process.withLock { $0 = process }

        if let input = request.standardInput {
            let handle = standardInput.fileHandleForWriting
            controlQueue.async {
                try? handle.write(contentsOf: input)
                try? handle.close()
            }
        }
        if let timeout = request.timeout {
            let nanoseconds = UInt64(max(0, timeout.components.seconds)) * 1_000_000_000
                + UInt64(max(0, timeout.components.attoseconds / 1_000_000_000))
            controlQueue.asyncAfter(deadline: .now() + .nanoseconds(Int(min(nanoseconds, UInt64(Int.max))))) { [self] in
                stop(reason: .timeout)
            }
        }
    }

    /// Terminates the process (SIGTERM, then SIGKILL after the grace period).
    func stop(reason: StopReason) {
        let shouldStop = state.withLock { state -> Bool in
            guard state.terminated == nil, state.stopReason == nil else { return false }
            state.stopReason = reason
            return true
        }
        guard shouldStop, let process = process.withLock({ $0 }), process.isRunning else { return }
        process.terminate()
        let grace = request.terminationGracePeriod
        let graceNanoseconds = Int(grace.components.seconds) * 1_000_000_000 + Int(grace.components.attoseconds / 1_000_000_000)
        let pid = process.processIdentifier
        controlQueue.asyncAfter(deadline: .now() + .nanoseconds(graceNanoseconds)) {
            if process.isRunning { kill(pid, SIGKILL) }
        }
    }

    private func drain(_ handle: FileHandle, on queue: DispatchQueue, _ wrap: @escaping @Sendable (Data) -> ProcessOutput) {
        let continuation = continuation
        queue.async { [self] in
            while true {
                let data = handle.availableData
                if data.isEmpty { break }
                continuation.yield(wrap(data))
            }
            state.withLock { $0.openStreams -= 1 }
            finishIfComplete()
        }
    }

    private func finishIfComplete() {
        let result = state.withLock { state -> (status: Int32, bySignal: Bool, reason: StopReason?)? in
            guard !state.finished, state.openStreams == 0, let terminated = state.terminated else { return nil }
            state.finished = true
            return (terminated.status, terminated.bySignal, state.stopReason)
        }
        guard let result else { return }
        switch result.reason {
        case .timeout?:
            continuation.finish(throwing: ExplorerError(.timeout, url: request.executable, itemName: request.executable.lastPathComponent))
        case .cancelled?:
            continuation.finish(throwing: ExplorerError(.cancelled, url: request.executable, itemName: request.executable.lastPathComponent))
        case nil:
            continuation.yield(.exited(status: result.status, terminatedBySignal: result.bySignal))
            continuation.finish()
        }
    }

    private func finish(throwing error: any Error) {
        let shouldFinish = state.withLock { state -> Bool in
            guard !state.finished else { return false }
            state.finished = true
            return true
        }
        if shouldFinish { continuation.finish(throwing: error) }
    }
}
