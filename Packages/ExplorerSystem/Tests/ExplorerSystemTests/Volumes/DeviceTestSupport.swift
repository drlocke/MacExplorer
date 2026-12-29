import ExplorerCore
import Foundation
import Synchronization
@testable import ExplorerSystem

// Test doubles of the volume, network, cloud and device services. Names carry a "Device"
// prefix so they never collide with other test files of this target.

/// A manual clock: `sleep(for:)` suspends until ``advance(by:)`` moves the time past the
/// deadline.
final class DeviceManualClock: MonitoringClock, @unchecked Sendable {
    // @unchecked: all state is guarded by `lock`.
    private let lock = NSLock()
    private var current: Duration = .zero
    private var wall: Date
    private var sleepers: [(id: UUID, deadline: Duration, continuation: CheckedContinuation<Void, any Error>)] = []

    init(wallStart: Date = Date(timeIntervalSince1970: 1_800_000_000)) {
        wall = wallStart
    }

    var now: Duration { lock.withLock { current } }
    var wallNow: Date { lock.withLock { wall } }

    /// The number of tasks currently sleeping on the clock.
    var sleeperCount: Int { lock.withLock { sleepers.count } }

    func sleep(for duration: Duration) async throws {
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let resumeNow = lock.withLock { () -> Bool in
                    if duration <= .zero { return true }
                    sleepers.append((id, current + duration, continuation))
                    return false
                }
                if resumeNow { continuation.resume() }
            }
        } onCancel: {
            let cancelled = lock.withLock { () -> CheckedContinuation<Void, any Error>? in
                guard let index = sleepers.firstIndex(where: { $0.id == id }) else { return nil }
                return sleepers.remove(at: index).continuation
            }
            cancelled?.resume(throwing: CancellationError())
        }
    }

    /// Moves the time forward and wakes the sleepers whose deadline passed.
    func advance(by duration: Duration) {
        let due = lock.withLock { () -> [CheckedContinuation<Void, any Error>] in
            current += duration
            wall = wall.addingTimeInterval(DeviceSupport.seconds(duration))
            let ready = sleepers.filter { $0.deadline <= current }
            sleepers.removeAll { $0.deadline <= current }
            return ready.map(\.continuation)
        }
        for continuation in due { continuation.resume() }
    }

    /// Waits until at least `count` tasks sleep on the clock (so an advance reaches them).
    func waitForSleepers(_ count: Int = 1, timeout: Duration = .seconds(5)) async throws {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while sleeperCount < count {
            if clock.now > deadline { throw DeviceTestError.timeout("waiting for \(count) sleepers") }
            try await Task.sleep(for: .milliseconds(2))
        }
    }

    /// Advances in steps, letting woken tasks run between them.
    func advance(by duration: Duration, steps: Int) async {
        let step = duration / steps
        for _ in 0..<steps {
            advance(by: step)
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(5))
        }
    }
}

enum DeviceTestError: Error, CustomStringConvertible {
    case timeout(String)
    case scripted(String)

    var description: String {
        switch self {
        case .timeout(let text): "timeout: \(text)"
        case .scripted(let text): text
        }
    }
}

/// A process runner that records every request and answers from a script.
final class DeviceScriptedRunner: ProcessRunning, @unchecked Sendable {
    // @unchecked: state guarded by `lock`.
    typealias Responder = @Sendable (ProcessRequest) throws -> ProcessResult

    private let lock = NSLock()
    private var recorded: [ProcessRequest] = []
    private var responders: [(matches: @Sendable (ProcessRequest) -> Bool, respond: Responder)] = []
    private let fallback: Responder

    init(fallback: @escaping Responder = { _ in ProcessResult(exitStatus: 0) }) {
        self.fallback = fallback
    }

    /// Answers requests whose tool name and first arguments match.
    func on(_ tool: String, _ prefix: [String] = [], respond: @escaping Responder) {
        lock.withLock {
            responders.append(({ request in
                request.executable.lastPathComponent == tool && Array(request.arguments.prefix(prefix.count)) == prefix
            }, respond))
        }
    }

    /// Answers with fixed output.
    func on(_ tool: String, _ prefix: [String] = [], output: String, error: String = "", status: Int32 = 0) {
        on(tool, prefix) { _ in ProcessResult(exitStatus: status, standardOutput: Data(output.utf8), standardError: Data(error.utf8)) }
    }

    var requests: [ProcessRequest] { lock.withLock { recorded } }

    func requests(for tool: String) -> [ProcessRequest] { requests.filter { $0.executable.lastPathComponent == tool } }

    private func result(for request: ProcessRequest) throws -> ProcessResult {
        let responder = lock.withLock { () -> Responder in
            recorded.append(request)
            return responders.last(where: { $0.matches(request) })?.respond ?? fallback
        }
        return try responder(request)
    }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        try result(for: request)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        AsyncThrowingStream { continuation in
            do {
                let result = try result(for: request)
                if !result.standardOutput.isEmpty { continuation.yield(.standardOutput(result.standardOutput)) }
                if !result.standardError.isEmpty { continuation.yield(.standardError(result.standardError)) }
                continuation.yield(.exited(status: result.exitStatus, terminatedBySignal: result.wasTerminatedBySignal))
                continuation.finish()
            } catch {
                continuation.finish(throwing: error)
            }
        }
    }
}

/// A fixed mount table.
final class DeviceFakeMountTable: MountTableReading, @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [MountEntry]
    private var statisticsCalls = 0

    init(_ entries: [MountEntry]) {
        self.entries = entries
    }

    func set(_ entries: [MountEntry]) { lock.withLock { self.entries = entries } }

    func mounts() -> [MountEntry] { lock.withLock { entries } }

    var statisticsCallCount: Int { lock.withLock { statisticsCalls } }

    func statistics(ofMountPoint path: String) throws -> MountEntry {
        try lock.withLock {
            statisticsCalls += 1
            guard let entry = entries.first(where: { $0.mountPoint == path }) else { throw ExplorerError.posix(ENOENT) }
            return entry
        }
    }
}

/// DiskArbitration with recorded descriptions and calls.
final class DeviceFakeDiskArbitration: DiskArbitrationProviding, @unchecked Sendable {
    enum Call: Hashable {
        case mount(String)
        case unmount(String, DiskUnmountOptions)
        case eject(String)
        case rename(String, String)
    }

    private let lock = NSLock()
    private var disks: [String: DiskDescription]
    private var calls: [Call] = []
    private var failures: [String: DiskArbitrationFailure] = [:]
    private let hub = DeviceEventHub<DiskArbitrationEvent>()

    init(_ disks: [DiskDescription] = []) {
        self.disks = Dictionary(uniqueKeysWithValues: disks.map { ($0.bsdName, $0) })
    }

    var recordedCalls: [Call] { lock.withLock { calls } }

    /// Makes the next calls for a BSD name fail ("unmount:disk4", "eject:disk4", "rename:disk4s1").
    func fail(_ operation: String, with failure: DiskArbitrationFailure) { lock.withLock { failures[operation] = failure } }
    func clearFailures() { lock.withLock { failures.removeAll() } }

    func emit(_ event: DiskArbitrationEvent) { hub.publish(event) }

    func description(bsdName: String) -> DiskDescription? { lock.withLock { disks[bsdName] } }

    func description(volumePath: URL) -> DiskDescription? {
        lock.withLock { disks.values.first { $0.volumePath.map(DeviceSupport.normalizedPath) == DeviceSupport.normalizedPath(volumePath) } }
    }

    func allDisks() -> [DiskDescription] { lock.withLock { Array(disks.values) } }

    private func record(_ call: Call, key: String) throws {
        try lock.withLock {
            calls.append(call)
            if let failure = failures[key] { throw failure }
        }
    }

    func mount(bsdName: String) async throws -> URL? {
        try record(.mount(bsdName), key: "mount:" + bsdName)
        return URL(fileURLWithPath: "/Volumes/" + bsdName)
    }

    func unmount(bsdName: String, options: DiskUnmountOptions) async throws {
        try record(.unmount(bsdName, options), key: "unmount:" + bsdName)
    }

    func eject(wholeDiskBSDName: String) async throws {
        try record(.eject(wholeDiskBSDName), key: "eject:" + wholeDiskBSDName)
    }

    func rename(bsdName: String, to name: String) async throws {
        try record(.rename(bsdName, name), key: "rename:" + bsdName)
    }

    func events() -> AsyncStream<DiskArbitrationEvent> { hub.subscribe() }
}

/// Resource values by mount point, with call counting.
final class DeviceFakeResourceReader: VolumeResourceReading, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: VolumeResourceValues]
    private var importantUsage: [String: Int64] = [:]
    private var reads: [String] = []
    private var importantReads: [String] = []
    private var renames: [(String, String)] = []
    private var renameFails = false
    private var delay: TimeInterval = 0
    /// Holds reads until ``releaseReads()`` (bounded at 30 s so a failing test never hangs).
    private let gate = NSCondition()
    private var isHeld = false

    init(_ values: [String: VolumeResourceValues] = [:]) {
        self.values = values
    }

    /// Makes every read wait until ``releaseReads()``: a test proves that a result arrived while
    /// the read was still running, without wall-clock bounds.
    func holdReads() {
        gate.lock()
        isHeld = true
        gate.unlock()
    }

    func releaseReads() {
        gate.lock()
        isHeld = false
        gate.broadcast()
        gate.unlock()
    }

    func set(_ value: VolumeResourceValues, for path: String) { lock.withLock { values[path] = value } }
    func setRenameFails(_ fails: Bool) { lock.withLock { renameFails = fails } }
    func setDelay(_ seconds: TimeInterval) { lock.withLock { delay = seconds } }

    var readPaths: [String] { lock.withLock { reads } }
    var importantUsageReads: [String] { lock.withLock { importantReads } }
    var renameCalls: [(String, String)] { lock.withLock { renames } }

    func values(forVolumeAt mountPoint: URL) throws -> VolumeResourceValues {
        let (value, wait) = lock.withLock { () -> (VolumeResourceValues?, TimeInterval) in
            reads.append(mountPoint.path)
            return (values[mountPoint.path], delay)
        }
        if wait > 0 { Thread.sleep(forTimeInterval: wait) }
        gate.lock()
        let deadline = Date().addingTimeInterval(30)
        while isHeld, gate.wait(until: deadline) {}
        gate.unlock()
        guard let value else { throw ExplorerError.posix(ENOENT, url: mountPoint) }
        return value
    }

    func availableCapacityForImportantUsage(ofVolumeAt mountPoint: URL) throws -> Int64? {
        lock.withLock {
            importantReads.append(mountPoint.path)
            return importantUsage[mountPoint.path]
        }
    }

    func setVolumeName(_ name: String, ofVolumeAt mountPoint: URL) throws {
        try lock.withLock {
            renames.append((mountPoint.path, name))
            if renameFails { throw ExplorerError.posix(EPERM, url: mountPoint) }
        }
    }
}

/// Fixed IORegistry answers.
struct DeviceFakeMediaProbe: IOMediaProbing {
    var mediumTypes: [String: MediumType] = [:]
    var physicalWholeDisks: [String: String] = [:]

    func mediumType(bsdName: String) -> MediumType { mediumTypes[bsdName] ?? .solidState }

    func physicalWholeDisk(bsdName: String) -> String? {
        physicalWholeDisks[bsdName] ?? DiskDescriptionDecoder.wholeDiskName(of: bsdName)
    }
}

/// Root probes with fixed answers.
final class DeviceFakeRootProbe: VolumeRootProbing, @unchecked Sendable {
    private let lock = NSLock()
    var dcimRoots: Set<String>
    var trash: [String: [URL]]
    var sizes: [String: Int64]
    var trashError: (any Error)?
    var sizeDelay: TimeInterval = 0
    private var dcimChecks = 0

    init(dcimRoots: Set<String> = [], trash: [String: [URL]] = [:], sizes: [String: Int64] = [:]) {
        self.dcimRoots = dcimRoots
        self.trash = trash
        self.sizes = sizes
    }

    var dcimCheckCount: Int { lock.withLock { dcimChecks } }

    func hasDCIMFolder(at root: URL) -> Bool {
        lock.withLock {
            dcimChecks += 1
            return dcimRoots.contains(root.path)
        }
    }

    func trashEntries(at root: URL, userID: UInt32) throws -> [URL] {
        if let trashError { throw trashError }
        return trash[root.path] ?? []
    }

    func allocatedSize(of item: URL, deadline: ContinuousClock.Instant) -> Int64? {
        if sizeDelay > 0 { Thread.sleep(forTimeInterval: sizeDelay) }
        if ContinuousClock().now > deadline { return nil }
        return sizes[item.lastPathComponent] ?? 0
    }
}

/// Records posted notifications.
final class DeviceRecordingNotifier: DeviceNotificationPosting, @unchecked Sendable {
    private let lock = NSLock()
    private var posts: [DeviceNotification] = []
    private var removals: [String] = []
    private let state: DeviceNotificationAuthorization

    init(authorization: DeviceNotificationAuthorization = .authorized) {
        state = authorization
    }

    var posted: [DeviceNotification] { lock.withLock { posts } }
    /// The identifiers of the withdrawn notifications, in order.
    var removed: [String] { lock.withLock { removals } }

    func remove(notificationID: String) async {
        lock.withLock { removals.append(notificationID) }
    }

    func authorization() async -> DeviceNotificationAuthorization { state }

    func post(_ notification: DeviceNotification) async throws {
        guard state != .denied else { throw ExplorerError(.accessDenied) }
        lock.withLock { posts.append(notification) }
    }
}

/// Collects the elements of an async stream in the background.
final class DeviceStreamCollector<Element: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var items: [Element] = []
    private var task: Task<Void, Never>?

    init(_ stream: AsyncStream<Element>) {
        task = Task { [weak self] in
            for await item in stream { self?.append(item) }
        }
    }

    private func append(_ item: Element) { lock.withLock { items.append(item) } }

    var elements: [Element] { lock.withLock { items } }

    func cancel() { task?.cancel() }

    deinit { task?.cancel() }
}

// MARK: - Fixtures

enum DeviceFixtures {
    static let startupMount = MountEntry(
        mountPoint: "/", mountedFrom: "/dev/disk3s5s1", fileSystemType: "apfs",
        flags: [.readOnly, .local, .rootFileSystem, .journaled, .snapshot], blockSize: 4096, totalBlocks: 487_099_056,
        availableBlocks: 200_000_000, fileSystemID: [16_777_232, 26]
    )
    static let dataMount = MountEntry(
        mountPoint: "/System/Volumes/Data", mountedFrom: "/dev/disk3s1", fileSystemType: "apfs", flags: [.local, .journaled, .dontBrowse],
        extendedFlags: 0x1, blockSize: 4096, totalBlocks: 487_099_056, availableBlocks: 200_000_000, fileSystemID: [16_777_233, 26]
    )
    static let devMount = MountEntry(mountPoint: "/dev", mountedFrom: "devfs", fileSystemType: "devfs", flags: [.local, .dontBrowse])
    static let vmMount = MountEntry(mountPoint: "/System/Volumes/VM", mountedFrom: "/dev/disk3s6", fileSystemType: "apfs",
                                    flags: [.local, .journaled, .dontBrowse, .noExec])
    static let autoHome = MountEntry(mountPoint: "/System/Volumes/Data/home", mountedFrom: "map auto_home", fileSystemType: "autofs",
                                     flags: [.automounted, .dontBrowse])

    static func usbMount(name: String = "KINGSTON", bsd: String = "disk4s1", type: String = "exfat", total: UInt64 = 1_000_000,
                         available: UInt64 = 400_000, flags: MountFlags = [.local, .noSUID, .noDev, .ignoreOwnership]) -> MountEntry {
        MountEntry(mountPoint: "/Volumes/\(name)", mountedFrom: "/dev/\(bsd)", fileSystemType: type, flags: flags, blockSize: 4096,
                   totalBlocks: total, availableBlocks: available, fileSystemID: [Int32(bsd.count), 99], ownerUID: 501)
    }

    static func smbMount(share: String = "Photos", server: String = "nas.local", user: String? = "alex") -> MountEntry {
        let from = user.map { "//\($0)@\(server)/\(share)" } ?? "//\(server)/\(share)"
        return MountEntry(mountPoint: "/Volumes/\(share)", mountedFrom: from, fileSystemType: "smbfs", flags: [.noSUID, .noDev],
                          blockSize: 4096, totalBlocks: 2_000_000, availableBlocks: 1_000_000, fileSystemID: [50, 51])
    }

    static let startupDisk = DiskDescription(
        bsdName: "disk3s5", wholeDiskBSDName: "disk3", deviceProtocol: "Apple Fabric", deviceModel: "APPLE SSD", isInternal: true,
        mediaName: "Macintosh HD", mediaContent: "41504653-0000-11AA-AA11-00306543ECAC", isWritable: true, volumeKind: "apfs",
        volumeName: "Macintosh HD", volumeType: "APFS", isMountable: true, volumeUUID: "0D06D704-16E8-4273-A29C-F578CFDDDC04"
    )
    static let dataDisk = DiskDescription(
        bsdName: "disk3s1", wholeDiskBSDName: "disk3", deviceProtocol: "Apple Fabric", isInternal: true, isEncrypted: true,
        volumeKind: "apfs", volumeName: "Macintosh HD - Data", volumeType: "APFS (Encrypted)", isMountable: true,
        volumePath: URL(fileURLWithPath: "/System/Volumes/Data"), volumeUUID: "8BF72056-F7CF-458B-852E-B0ADEDDCA77E"
    )

    static func usbDisk(bsd: String = "disk4s1", name: String = "KINGSTON", protocol deviceProtocol: String = "USB", removable: Bool = true,
                        mediaName: String? = "DataTraveler", model: String? = "DataTraveler 3.0", kind: String = "exfat",
                        content: String = "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7", mediaKind: String = "IOMedia") -> DiskDescription {
        DiskDescription(
            bsdName: bsd, wholeDiskBSDName: DiskDescriptionDecoder.wholeDiskName(of: bsd), deviceProtocol: deviceProtocol, deviceModel: model,
            deviceVendor: "Kingston", isInternal: false, mediaName: mediaName, mediaKind: mediaKind, mediaContent: content,
            isRemovable: removable, isEjectable: removable, volumeKind: kind, volumeName: name, isMountable: true,
            volumePath: URL(fileURLWithPath: "/Volumes/\(name)"), volumeUUID: "B735E734-4041-3C10-8ED1-02166DBC\(bsd.count)0\(name.count)C"
        )
    }

    static func imageDisk(bsd: String = "disk16s1", name: String = "TESTX", kind: String = "exfat") -> DiskDescription {
        DiskDescription(
            bsdName: bsd, wholeDiskBSDName: DiskDescriptionDecoder.wholeDiskName(of: bsd), deviceProtocol: "Virtual Interface",
            deviceModel: "Disk Image", deviceVendor: "Apple", mediaName: "disk image", mediaContent: "EBD0A0A2-B9E5-4433-87C0-68B6B72699C7",
            isRemovable: true, isEjectable: true, volumeKind: kind, volumeName: name, isMountable: true,
            volumePath: URL(fileURLWithPath: "/Volumes/\(name)"), volumeUUID: "11111111-2222-3333-4444-5555555555\(bsd.count)5"
        )
    }

    static func resources(name: String, format: String? = nil, uuid: String? = nil, local: Bool = true, readOnly: Bool = false,
                          removable: Bool = false, ejectable: Bool = false, isInternal: Bool = false, root: Bool = false,
                          remount: URL? = nil, encrypted: Bool = false) -> VolumeResourceValues {
        VolumeResourceValues(
            name: name, localizedName: name, localizedFormatDescription: format, uuid: uuid, isInternal: isInternal, isRemovable: removable,
            isEjectable: ejectable, isLocal: local, isReadOnly: readOnly, isRootFileSystem: root, isBrowsable: true, isEncrypted: encrypted,
            isJournaling: false, supportsCaseSensitiveNames: false, supportsHardLinks: !removable, supportsSymbolicLinks: true,
            supportsPersistentIDs: !removable, supportsRenaming: true, urlForRemounting: remount, maximumNameLength: 255
        )
    }

    /// A volume record from minimal inputs.
    static func record(_ kind: VolumeKind, name: String = "Volume", type: String = "apfs", mountPoint: String? = nil, uuid: String? = nil,
                       bsd: String? = nil, removable: Bool = false, ejectable: Bool = false, readOnly: Bool = false, local: Bool = true,
                       remount: URL? = nil, dcim: Bool = false, opticalMedia: OpticalMediaKind? = nil, physical: String? = nil,
                       capacity: VolumeCapacity? = nil, protocol deviceProtocol: String? = nil, encrypted: Bool = false,
                       flags: MountFlags = [.local]) -> VolumeRecord {
        let point = mountPoint ?? (kind == .startup ? "/" : "/Volumes/\(name)")
        return VolumeRecord(
            id: VolumeID(rawValue: uuid ?? "id-\(name)-\(point)"), mountPoint: URL(fileURLWithPath: point, isDirectory: true), name: name,
            fileSystemType: type, uuid: uuid, bsdName: bsd, wholeDiskBSDName: bsd.flatMap(DiskDescriptionDecoder.wholeDiskName(of:)),
            physicalWholeDiskBSDName: physical ?? bsd.flatMap(DiskDescriptionDecoder.wholeDiskName(of:)), deviceProtocol: deviceProtocol,
            kind: kind, opticalMedia: opticalMedia, isLocal: local, isInternal: kind == .startup || kind == .internalDisk,
            isRemovable: removable, isEjectable: ejectable, isReadOnly: readOnly, isEncrypted: encrypted, mountFlags: flags,
            mountedFrom: bsd.map { "/dev/" + $0 } ?? "", remountURL: remount, capacity: capacity, hasDCIMFolder: dcim,
            supportsTrash: local && !readOnly && kind != .optical
        )
    }
}

/// Records the requests sent to the privileged helper.
final class DeviceFakeAdministrator: AdministratorCommandRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [ProcessRequest] = []
    private let result: @Sendable (ProcessRequest) throws -> ProcessResult

    init(result: @escaping @Sendable (ProcessRequest) throws -> ProcessResult = { _ in ProcessResult(exitStatus: 0) }) {
        self.result = result
    }

    var requests: [ProcessRequest] { lock.withLock { recorded } }

    func runAsAdministrator(_ request: ProcessRequest) async throws -> ProcessResult {
        lock.withLock { recorded.append(request) }
        return try result(request)
    }
}

/// Runs the real tools through Core's ``ProcessRunner`` and records every request (argument
/// capture for "passwords only on standard input").
final class DeviceRecordingRunner: ProcessRunning, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [ProcessRequest] = []
    private let runner = ProcessRunner()

    var requests: [ProcessRequest] { lock.withLock { recorded } }

    func run(_ request: ProcessRequest) async throws -> ProcessResult {
        lock.withLock { recorded.append(request) }
        return try await runner.run(request)
    }

    func stream(_ request: ProcessRequest) -> AsyncThrowingStream<ProcessOutput, any Error> {
        lock.withLock { recorded.append(request) }
        return runner.stream(request)
    }
}

/// An in-memory password store (tests never touch the user's Keychain).
final class DeviceMemoryPasswordStore: DevicePasswordStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: DiskPassword] = [:]
    private var labels: [String: String] = [:]

    private func key(_ service: String, _ account: String) -> String { service + "|" + account }

    var count: Int { lock.withLock { items.count } }
    func label(service: String, account: String) -> String? { lock.withLock { labels[key(service, account)] } }

    func password(service: String, account: String) throws -> DiskPassword? { lock.withLock { items[key(service, account)] } }

    func setPassword(_ password: DiskPassword, service: String, account: String, label: String) throws {
        lock.withLock {
            items[key(service, account)] = password
            labels[key(service, account)] = label
        }
    }

    func deletePassword(service: String, account: String) throws {
        lock.withLock { _ = items.removeValue(forKey: key(service, account)) }
    }

    func accounts(service: String) throws -> Set<String> {
        lock.withLock { Set(items.keys.filter { $0.hasPrefix(service + "|") }.map { String($0.dropFirst(service.count + 1)) }) }
    }
}

/// Whether `hdiutil` can create and attach images in this environment (integration tests).
enum DeviceDiskImageSupport {
    static let isAvailable: Bool = {
        guard FileManager.default.isExecutableFile(atPath: "/usr/bin/hdiutil") else { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["info"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
            return process.terminationStatus == 0
        } catch {
            return false
        }
    }()

    /// How often ``fixture(_:output:runner:)`` runs a failing `hdiutil` step.
    static let fixtureAttempts = 3

    /// Runs one `hdiutil` step that only prepares a test fixture (`create`, `convert`,
    /// `makehybrid`, `attach -nomount`) and returns its last result for the caller's `#require`.
    ///
    /// While other processes create or attach images, DiskImages refuses work transiently
    /// ("hdiutil: create failed - Resource temporarily unavailable", "… Directory not empty" at
    /// load averages above 12), which says nothing about the code under test. A failed step is
    /// therefore run up to ``fixtureAttempts`` times with a short pause; `output` (a half-written
    /// image) is removed before each new attempt, because `hdiutil` refuses to overwrite it.
    static func fixture(_ arguments: [String], output: URL? = nil,
                        runner: any ProcessRunning = ProcessRunner()) async throws -> ProcessResult {
        let request = ProcessRequest(executable: URL(fileURLWithPath: "/usr/bin/hdiutil"), arguments: arguments)
        var attempt = 1
        while true {
            let result = try await runner.run(request)
            if result.succeeded || attempt >= fixtureAttempts { return result }
            if let output { try? FileManager.default.removeItem(at: output) }
            try await Task.sleep(for: .milliseconds(500 * attempt))
            attempt += 1
        }
    }
}
