import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The system calls of the engine that tests can observe and fail (OPS-G021, OPS-G029,
/// OPS-G033, OPS-048, OPS-G032 are verified with injected errors; OPS-G006, OPS-G008 and
/// OPS-G020 by observing calls, flushes and descriptors).
public enum IOCall: String, Sendable, Hashable, CaseIterable {
    /// Opening a source file or directory for reading.
    case openSource
    /// Reading source data (the data phase of `fcopyfile`, the rescue loop).
    case readSource
    /// Reading source metadata (`fstatat`, `readdir`, `readlink`).
    case readMetadata
    /// Creating a temp file, placeholder, folder or link in the destination.
    case create
    /// Writing destination data.
    case write
    /// Writing destination metadata (times, flags, extended attributes).
    case writeMetadata
    /// `fsync`.
    case flush
    /// `fcntl(F_FULLFSYNC)`: a durability barrier (OPS-G008).
    case fullFlush
    /// `fcntl(F_BARRIERFSYNC)`.
    case barrierFlush
    /// An APFS clone (`fclonefileat`).
    case clone
    /// `renameatx_np(RENAME_EXCL)`.
    case renameExclusive
    /// `renameatx_np(RENAME_SWAP)`.
    case renameSwap
    /// A plain `renameat` (placeholder method, case-only renames).
    case rename
    /// `unlinkat` of a file or link.
    case unlink
    /// `unlinkat(AT_REMOVEDIR)`.
    case removeDirectory
    /// Moving an item to the Trash.
    case trash
    /// `chflags`.
    case setFlags
}

/// One observed call.
public struct IOEvent: Sendable, Hashable, CustomStringConvertible {
    public var call: IOCall
    /// The path (or the name inside the directory) the call works on.
    public var path: String

    public init(call: IOCall, path: String) {
        self.call = call
        self.path = path
    }

    public var description: String { "\(call.rawValue) \(path)" }
}

/// Thrown by an injected crash point: the worker stops at once without any cleanup, leaving the
/// file system and the journal exactly as a killed process would (OPS-G005, OPS-G007, OPS-G010).
public struct SimulatedCrash: Error, Hashable, Sendable {
    public var event: IOEvent

    public init(event: IOEvent) {
        self.event = event
    }
}

/// Fault injection and observation of the engine's system calls. Production code passes `nil`;
/// tests inject errors (`EIO`, `ENOSPC`, `EMFILE`, `ENOTCONN` …), crash points and hooks that
/// run right before a call (for example a writer that appends to a source while it is copied).
public final class IOHooks: Sendable {
    private struct Fault {
        var call: IOCall
        var pathSuffix: String?
        var code: Int32
        var remaining: Int
        var skip: Int
    }

    private struct Crash {
        var call: IOCall
        var pathSuffix: String?
        var skip: Int
    }

    private struct Before {
        var call: IOCall
        var pathSuffix: String?
        var action: @Sendable (IOEvent) -> Void
        var once: Bool
    }

    private struct State {
        var faults: [Fault] = []
        var crashes: [Crash] = []
        var befores: [Before] = []
        var events: [IOEvent] = []
        var recordsEvents = true
        var openDescriptors = 0
        var peakDescriptors = 0
        var copyBlockSizes: [Int] = []
        var availableSpace: [String: Int64] = [:]
    }

    private let state = Mutex(State())

    public init(recordsEvents: Bool = true) {
        state.withLock { $0.recordsEvents = recordsEvents }
    }

    // MARK: Configuration

    /// Makes the next `times` calls of `call` whose path ends with `pathSuffix` fail with `code`,
    /// after letting `skip` matching calls pass.
    public func inject(_ code: Int32, into call: IOCall, matching pathSuffix: String? = nil, times: Int = 1, after skip: Int = 0) {
        state.withLock { $0.faults.append(Fault(call: call, pathSuffix: pathSuffix, code: code, remaining: times, skip: skip)) }
    }

    /// Makes the worker stop like a killed process at the matching call (after `skip` matching
    /// calls passed). The call itself is not performed.
    public func crash(at call: IOCall, matching pathSuffix: String? = nil, after skip: Int = 0) {
        state.withLock { $0.crashes.append(Crash(call: call, pathSuffix: pathSuffix, skip: skip)) }
    }

    /// Runs `action` right before every (or the first, `once`) matching call.
    public func before(_ call: IOCall, matching pathSuffix: String? = nil, once: Bool = true, _ action: @escaping @Sendable (IOEvent) -> Void) {
        state.withLock { $0.befores.append(Before(call: call, pathSuffix: pathSuffix, action: action, once: once)) }
    }

    /// Pretends that the volume of `folder` has `bytes` available (free-space pre-flight, OPS-069).
    public func setAvailableSpace(_ bytes: Int64?, forFolder folder: URL) {
        state.withLock { $0.availableSpace[folder.standardizedFileURL.path] = bytes }
    }

    /// The injected free space for a destination folder, if any.
    func availableSpace(forFolder folder: URL) -> Int64? {
        state.withLock { $0.availableSpace[folder.standardizedFileURL.path] }
    }

    /// Removes every injected fault, crash point and hook.
    public func reset() {
        state.withLock {
            $0.faults.removeAll()
            $0.crashes.removeAll()
            $0.befores.removeAll()
        }
    }

    // MARK: Observation

    /// The calls seen so far.
    public var events: [IOEvent] { state.withLock { $0.events } }

    /// The calls of one kind seen so far.
    public func events(of call: IOCall) -> [IOEvent] { state.withLock { $0.events.filter { $0.call == call } } }

    /// Forgets the recorded calls.
    public func clearEvents() { state.withLock { $0.events.removeAll() } }

    /// Descriptors the engine holds open right now (all jobs using these hooks).
    public var openDescriptors: Int { state.withLock { $0.openDescriptors } }

    /// The most descriptors the engine held open at the same time (OPS-G020).
    public var peakDescriptors: Int { state.withLock { $0.peakDescriptors } }

    /// The `COPYFILE_STATE_BSIZE` values of the data copies, in order (OPS-G033); 0 = default.
    public var copyBlockSizes: [Int] { state.withLock { $0.copyBlockSizes } }

    // MARK: Engine side

    /// Records the call, runs matching hooks and throws an injected fault or crash.
    func check(_ call: IOCall, path: String) throws(EngineIOError) {
        let event = IOEvent(call: call, path: path)
        var actions: [@Sendable (IOEvent) -> Void] = []
        let outcome = state.withLock { state -> Result<Void, EngineIOError> in
            if state.recordsEvents { state.events.append(event) }
            var index = 0
            while index < state.befores.count {
                let hook = state.befores[index]
                if hook.call == call, Self.matches(path, hook.pathSuffix) {
                    actions.append(hook.action)
                    if hook.once {
                        state.befores.remove(at: index)
                        continue
                    }
                }
                index += 1
            }
            for (crashIndex, crash) in state.crashes.enumerated() where crash.call == call && Self.matches(path, crash.pathSuffix) {
                if crash.skip > 0 {
                    state.crashes[crashIndex].skip -= 1
                    continue
                }
                state.crashes.remove(at: crashIndex)
                return .failure(.crash(SimulatedCrash(event: event)))
            }
            for (faultIndex, fault) in state.faults.enumerated() where fault.call == call && Self.matches(path, fault.pathSuffix) {
                if fault.skip > 0 {
                    state.faults[faultIndex].skip -= 1
                    continue
                }
                state.faults[faultIndex].remaining -= 1
                if state.faults[faultIndex].remaining <= 0 { state.faults.remove(at: faultIndex) }
                return .failure(.posix(fault.code, call: call, path: path))
            }
            return .success(())
        }
        for action in actions { action(event) }
        if case .failure(let error) = outcome { throw error }
    }

    func descriptorOpened() {
        state.withLock {
            $0.openDescriptors += 1
            $0.peakDescriptors = max($0.peakDescriptors, $0.openDescriptors)
        }
    }

    func descriptorClosed() {
        state.withLock { $0.openDescriptors = max(0, $0.openDescriptors - 1) }
    }

    func recordBlockSize(_ size: Int) {
        state.withLock { $0.copyBlockSizes.append(size) }
    }

    private static func matches(_ path: String, _ suffix: String?) -> Bool {
        guard let suffix else { return true }
        return path.hasSuffix(suffix)
    }
}

/// The injected crash point behind `error`, if any. Workers rethrow it at once and skip every
/// cleanup, so the file system and the journal look exactly as after a killed process.
func simulatedCrash(in error: any Error) -> SimulatedCrash? {
    if let crash = error as? SimulatedCrash { return crash }
    if case .crash(let crash)? = error as? EngineIOError { return crash }
    return nil
}

/// A failed system call of the engine: the `errno`, the call and the path, or a simulated crash.
enum EngineIOError: Error, Sendable {
    case posix(Int32, call: IOCall, path: String)
    case crash(SimulatedCrash)

    var code: Int32 {
        switch self {
        case .posix(let code, _, _): code
        case .crash: ECANCELED
        }
    }
}
