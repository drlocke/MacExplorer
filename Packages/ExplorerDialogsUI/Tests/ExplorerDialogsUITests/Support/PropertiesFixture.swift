import AppKit
import ExplorerCore
@testable import ExplorerFileSystem
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSearch
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// A scripted ``PropertiesDataSource`` that records every call (every access goes through `lock`).
nonisolated final class FakePropertiesDataSource: PropertiesDataSource, @unchecked Sendable {
    private let lock = NSLock()
    private var attributesByPath: [String: ItemAttributes] = [:]
    private var sizesByPath: [String: [FolderSizeSnapshot]] = [:]
    private var sizeContinuations: [String: AsyncStream<FolderSizeSnapshot>.Continuation] = [:]
    private var holdsSizes = false
    private var writable: Set<PropertyField> = [.tags, .finderComment, .title, .subject, .authors, .rating, .year, .track, .keywords]
    private var removable: Set<PropertyField> = [.tags, .finderComment, .whereFrom, .title, .location]
    private var customIcons: Set<String> = []
    private var defaults: [String: ApplicationInfo] = [:]
    private var applicationLists: [String: [ApplicationInfo]] = [:]
    private var installed: [ApplicationInfo] = []
    private var versionLists: [String: FileVersionList] = [:]
    private var signatures: [String: CodeSignatureDetails] = [:]
    private var signatureTabs: Set<String> = []
    private var aliases: [String: AliasFacts] = [:]
    private var linkDestinations: [String: String] = [:]
    private var shortcuts: [String: InternetShortcutReader.Shortcut] = [:]
    private var shellLinks: [String: ShellLinkParser.ShellLink] = [:]
    private var aclEntries: [String: [ACLEntryInfo]] = [:]
    private var holdsACL = false
    private var aclWaiters: [CheckedContinuation<Void, Never>] = []
    private var holdsVolumeReads = false
    private var volumeReadWaiters: [CheckedContinuation<Void, Never>] = []
    private var accountList = PropertiesAccounts(
        users: [PropertiesAccount(principal: PermissionPrincipal(kind: .user, id: 501), name: "alex", fullName: "Alex Example"),
                PropertiesAccount(principal: PermissionPrincipal(kind: .user, id: 502), name: "sam")],
        groups: [PropertiesAccount(principal: .everyone, name: "everyone"), PropertiesAccount(principal: PermissionPrincipal(kind: .group, id: 20), name: "staff")],
        currentUserID: 501, currentUserGroups: [20, 12])
    private var access = EffectiveAccess(canRead: true, canWrite: true, canExecute: false, canDelete: true)
    private var facts = MacSystemFacts(computerName: "Alex’s Mac", modelIdentifier: "Mac16,10", modelName: "MacBook Pro", chip: "Apple M4", memory: 16 << 30,
                                       serialNumber: "C02TEST123", startupDisk: nil, uptime: 90_000, systemVersion: "26.1", systemBuild: "25B78")
    private var calls: [String] = []
    private var defaultChanges: [(app: URL, url: URL, typeWide: Bool)] = []
    private var restored: [(FileVersion, URL?)] = []
    private var renamedVolumes: [(VolumeRecord, String)] = []
    private var disksByVolume: [String: [VolumeDiskFacts]] = [:]
    private var indexing: SpotlightIndexingStatus? = .enabled
    private var ownershipChanges: [(VolumeRecord, Bool)] = []
    private var fileSharingOn = true
    private var sharePoints: [String: SharePoint] = [:]
    private var sharingCalls: [String] = []
    private var sharingError: ExplorerError?
    private var spotlight: [String: [SpotlightAttribute]] = [:]
    private var undoneRestores: [(URL, URL)] = []
    private var existingRestoreTargets: Set<String> = []
    private var restoreNames: [(String, Bool)] = []
    private var quotas: [String: VolumeQuotaReserve] = [:]
    private var customProperties: [String: [CustomDocumentProperty]] = [:]
    private var faviconData: Data?
    private var fileVault: FileVaultStatus?
    private var diskImages: [String: URL] = [:]

    /// Every call in order (method names).
    var callLog: [String] { lock.withLock { calls } }
    /// The default-app changes.
    var defaultApplicationChanges: [(app: URL, url: URL, typeWide: Bool)] { lock.withLock { defaultChanges } }
    /// The restored versions (destination for Restore To…).
    var restoredVersions: [(FileVersion, URL?)] { lock.withLock { restored } }
    /// The renamed volumes.
    var volumeRenames: [(VolumeRecord, String)] { lock.withLock { renamedVolumes } }
    /// "Ignore ownership" changes.
    var ownershipRequests: [(VolumeRecord, Bool)] { lock.withLock { ownershipChanges } }
    /// The sharing calls ("share /path as Name", "stop /path").
    var sharingLog: [String] { lock.withLock { sharingCalls } }

    private func record(_ call: String) { lock.withLock { calls.append(call) } }

    // MARK: Scripting

    func setAttributes(_ attributes: ItemAttributes, for url: URL) { lock.withLock { attributesByPath[url.dialogPath] = attributes } }
    func setSizes(_ snapshots: [FolderSizeSnapshot], for url: URL) { lock.withLock { sizesByPath[url.dialogPath] = snapshots } }
    func holdSizeStreams() { lock.withLock { holdsSizes = true } }
    func sendSize(_ snapshot: FolderSizeSnapshot, for url: URL, finish: Bool = false) {
        let continuation = lock.withLock { sizeContinuations[url.dialogPath] }
        continuation?.yield(snapshot)
        if finish { continuation?.finish() }
    }
    func hasOpenSizeStream(for url: URL) -> Bool { lock.withLock { sizeContinuations[url.dialogPath] != nil } }
    func setWritableFields(_ fields: Set<PropertyField>) { lock.withLock { writable = fields } }
    func setDefaultApplication(_ app: ApplicationInfo?, for url: URL) { lock.withLock { defaults[url.dialogPath] = app } }
    func setApplications(_ apps: [ApplicationInfo], for url: URL) { lock.withLock { applicationLists[url.dialogPath] = apps } }
    func setInstalledApplications(_ apps: [ApplicationInfo]) { lock.withLock { installed = apps } }
    func setVersions(_ list: FileVersionList, for url: URL) { lock.withLock { versionLists[url.dialogPath] = list } }
    func setSignature(_ details: CodeSignatureDetails, for url: URL) {
        lock.withLock {
            signatures[url.dialogPath] = details
            signatureTabs.insert(url.dialogPath)
        }
    }
    func setAlias(_ facts: AliasFacts, for url: URL) { lock.withLock { aliases[url.dialogPath] = facts } }
    func setSymbolicLinkDestination(_ destination: String, for url: URL) { lock.withLock { linkDestinations[url.dialogPath] = destination } }
    func setInternetShortcut(_ shortcut: InternetShortcutReader.Shortcut, for url: URL) { lock.withLock { shortcuts[url.dialogPath] = shortcut } }
    func setShellLink(_ link: ShellLinkParser.ShellLink, for url: URL) { lock.withLock { shellLinks[url.dialogPath] = link } }
    func setACL(_ entries: [ACLEntryInfo], for url: URL) { lock.withLock { aclEntries[url.dialogPath] = entries } }
    /// Keeps every ACL read waiting until ``releaseACL()`` (the Security tab's asynchronous load).
    func holdACL() { lock.withLock { holdsACL = true } }
    /// Answers the waiting ACL reads and stops holding new ones.
    func releaseACL() {
        let waiters = lock.withLock {
            holdsACL = false
            defer { aclWaiters = [] }
            return aclWaiters
        }
        for waiter in waiters { waiter.resume() }
    }
    /// Keeps the FileVault and disk reads of volumes waiting until ``releaseVolumeReads()`` (the
    /// General, Tools and Hardware tabs' asynchronous loads arrive after the window sized itself).
    func holdVolumeReads() { lock.withLock { holdsVolumeReads = true } }
    /// Answers the waiting volume reads and stops holding new ones.
    func releaseVolumeReads() {
        let waiters = lock.withLock {
            holdsVolumeReads = false
            defer { volumeReadWaiters = [] }
            return volumeReadWaiters
        }
        for waiter in waiters { waiter.resume() }
    }
    private func waitWhileVolumeReadsAreHeld() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let held = lock.withLock {
                guard holdsVolumeReads else { return false }
                volumeReadWaiters.append(continuation)
                return true
            }
            if !held { continuation.resume() }
        }
    }
    func setCustomIcon(_ has: Bool, for url: URL) {
        lock.withLock {
            if has { customIcons.insert(url.dialogPath) } else { customIcons.remove(url.dialogPath) }
        }
    }
    func setAccess(_ value: EffectiveAccess) { lock.withLock { access = value } }
    func setDisks(_ disks: [VolumeDiskFacts], for volume: VolumeRecord) { lock.withLock { disksByVolume[volume.id.rawValue] = disks } }
    func setIndexingStatus(_ status: SpotlightIndexingStatus?) { lock.withLock { indexing = status } }
    func setFileSharingOn(_ on: Bool) { lock.withLock { fileSharingOn = on } }
    func setSharePoint(_ point: SharePoint?, for url: URL) { lock.withLock { sharePoints[url.dialogPath] = point } }
    func setSharingError(_ error: ExplorerError?) { lock.withLock { sharingError = error } }
    func setSpotlightAttributes(_ attributes: [SpotlightAttribute], for url: URL) { lock.withLock { spotlight[url.dialogPath] = attributes } }
    func setExistingRestoreTarget(_ url: URL) { lock.withLock { _ = existingRestoreTargets.insert(url.dialogPath) } }
    func setQuota(_ quota: VolumeQuotaReserve?, for volume: VolumeRecord) { lock.withLock { quotas[volume.id.rawValue] = quota } }
    func setCustomProperties(_ properties: [CustomDocumentProperty], for url: URL) { lock.withLock { customProperties[url.dialogPath] = properties } }
    func setFavicon(_ data: Data?) { lock.withLock { faviconData = data } }
    func setFileVaultStatus(_ status: FileVaultStatus?) { lock.withLock { fileVault = status } }
    func setDiskImageSource(_ url: URL?, for volume: VolumeRecord) { lock.withLock { diskImages[volume.id.rawValue] = url } }
    /// The undone restores (item, replaced version).
    var undoneVersionRestores: [(URL, URL)] { lock.withLock { undoneRestores } }
    /// The names and replace flags of Restore To….
    var restoreToNames: [(String, Bool)] { lock.withLock { restoreNames } }

    // MARK: PropertiesDataSource

    func attributes(of url: URL) async throws -> ItemAttributes {
        record("attributes")
        if let attributes = lock.withLock({ attributesByPath[url.dialogPath] }) { return attributes }
        return Self.attributes(path: url.dialogPath, isDirectory: url.hasDirectoryPath)
    }

    func folderSizes(of url: URL) -> AsyncStream<FolderSizeSnapshot> {
        record("folderSizes")
        let (stream, continuation) = AsyncStream.makeStream(of: FolderSizeSnapshot.self)
        let (snapshots, holds) = lock.withLock { (sizesByPath[url.dialogPath] ?? [], holdsSizes) }
        lock.withLock { sizeContinuations[url.dialogPath] = continuation }
        continuation.onTermination = { [weak self] _ in self?.lock.withLock { self?.sizeContinuations[url.dialogPath] = nil } }
        for snapshot in snapshots { continuation.yield(snapshot) }
        if !holds { continuation.finish() }
        return stream
    }

    func writableFields(for url: URL) async -> Set<PropertyField> { lock.withLock { writable } }
    func removableFields(for url: URL) async -> Set<PropertyField> { lock.withLock { removable } }
    func hasCustomIcon(_ url: URL) async -> Bool { lock.withLock { customIcons.contains(url.dialogPath) } }
    func compression(of url: URL) async -> (isSupported: Bool, isCompressed: Bool) { (true, false) }
    func currentUserAccess(to url: URL) async -> EffectiveAccess { lock.withLock { access } }
    func effectiveAccess(to url: URL, for account: PermissionPrincipal, groups: Set<UInt32>) async -> EffectiveAccess? {
        EffectiveAccess(canRead: true, canWrite: false, canExecute: false, canDelete: false)
    }
    func accessControlEntries(of url: URL) async -> [ACLEntryInfo] {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let held = lock.withLock {
                guard holdsACL else { return false }
                aclWaiters.append(continuation)
                return true
            }
            if !held { continuation.resume() }
        }
        return lock.withLock { aclEntries[url.dialogPath] ?? [] }
    }
    func accounts() async -> PropertiesAccounts { lock.withLock { accountList } }
    func groupMemberships(of principal: PermissionPrincipal) async -> Set<UInt32> { [20, 12] }

    func defaultApplication(for url: URL) async -> ApplicationInfo? { lock.withLock { defaults[url.dialogPath] } }
    func applications(for url: URL) async -> [ApplicationInfo] { lock.withLock { applicationLists[url.dialogPath] ?? [] } }
    func installedApplications() async -> [ApplicationInfo] {
        record("installedApplications")
        return lock.withLock { installed }
    }
    func applicationInfo(at url: URL) async -> ApplicationInfo {
        ApplicationInfo(url: url, bundleIdentifier: nil, name: url.deletingPathExtension().lastPathComponent)
    }
    func setDefaultApplication(_ application: URL, forContentTypeOf url: URL, fallsBackToFile: Bool) async throws(ExplorerError) -> DefaultApplicationChange {
        lock.withLock { defaultChanges.append((application, url, true)) }
        return .allFilesOfType(.plainText)
    }
    func setDefaultApplication(_ application: URL, forFile url: URL) async throws(ExplorerError) {
        lock.withLock { defaultChanges.append((application, url, false)) }
    }

    func versions(of url: URL) async -> FileVersionList {
        lock.withLock { versionLists[url.dialogPath] } ?? FileVersionList(itemURL: url, versions: [], notes: [])
    }
    func openReadOnlyCopy(of version: FileVersion) async throws(ExplorerError) -> URL {
        record("openReadOnlyCopy")
        return version.contentURL
    }
    func restore(_ version: FileVersion) async throws(ExplorerError) -> URL? {
        lock.withLock { restored.append((version, nil)) }
        return URL(filePath: "/Users/alex/.Trash/\(version.name)")
    }
    func undoRestore(of item: URL, replacedVersion: URL) async throws(ExplorerError) {
        lock.withLock { undoneRestores.append((item, replacedVersion)) }
    }
    func restore(_ version: FileVersion, to folder: URL, name: String?, replacing: Bool) async throws(ExplorerError) -> URL {
        let destination = folder.appending(component: name ?? version.name)
        let taken = lock.withLock { existingRestoreTargets.contains(destination.dialogPath) }
        if taken, !replacing { throw ExplorerError(.alreadyExists, url: destination) }
        lock.withLock {
            restored.append((version, folder))
            restoreNames.append((name ?? version.name, replacing))
        }
        return destination
    }
    func quotaAndReserve(of volume: VolumeRecord) async -> VolumeQuotaReserve? { lock.withLock { quotas[volume.id.rawValue] } }
    func customDocumentProperties(of url: URL) async -> [CustomDocumentProperty] { lock.withLock { customProperties[url.dialogPath] ?? [] } }
    func favicon(for site: URL) async -> Data? {
        record("favicon")
        return lock.withLock { faviconData }
    }
    func fileVaultStatus() async -> FileVaultStatus? {
        record("fileVaultStatus")
        await waitWhileVolumeReadsAreHeld()
        return lock.withLock { fileVault }
    }
    func diskImageSource(of volume: VolumeRecord) async -> URL? {
        record("diskImageSource")
        return lock.withLock { diskImages[volume.id.rawValue] }
    }

    func showsSignatureTab(for url: URL) async -> Bool { lock.withLock { signatureTabs.contains(url.dialogPath) } }
    func signatureDetails(of url: URL) async -> CodeSignatureDetails {
        lock.withLock { signatures[url.dialogPath] } ?? CodeSignatureDetails(url: url, signature: .unsigned, validity: .unsigned)
    }

    func aliasFacts(of url: URL) async -> AliasFacts {
        lock.withLock { aliases[url.dialogPath] } ?? AliasFacts(original: nil, info: LinkResolver.AliasTargetInfo(), needsMount: false)
    }
    func symbolicLinkDestination(of url: URL) async -> String? { lock.withLock { linkDestinations[url.dialogPath] } }
    func internetShortcut(at url: URL) async -> InternetShortcutReader.Shortcut? { lock.withLock { shortcuts[url.dialogPath] } }
    func shellLink(at url: URL) async -> ShellLinkParser.ShellLink? { lock.withLock { shellLinks[url.dialogPath] } }

    func renameVolume(_ volume: VolumeRecord, to name: String) async throws -> String {
        lock.withLock { renamedVolumes.append((volume, name)) }
        return name
    }
    func disks(of volume: VolumeRecord) async -> [VolumeDiskFacts] {
        await waitWhileVolumeReadsAreHeld()
        return lock.withLock { disksByVolume[volume.id.rawValue] ?? [] }
    }
    func indexingStatus(of volume: VolumeRecord) async -> SpotlightIndexingStatus? { lock.withLock { indexing } }
    func setIgnoresOwnership(_ ignores: Bool, on volume: VolumeRecord) async throws {
        lock.withLock { ownershipChanges.append((volume, ignores)) }
    }
    func sharingState(of folder: URL) async -> FolderSharingState {
        lock.withLock { FolderSharingState(isFileSharingOn: fileSharingOn, sharePoint: sharePoints[folder.dialogPath], localHostName: "Alexs-Mac") }
    }
    func share(_ folder: URL, name: String) async throws {
        try lock.withLock {
            sharingCalls.append("share \(folder.dialogPath) as \(name)")
            if let sharingError { throw sharingError }
            sharePoints[folder.dialogPath] = SharePoint(name: name, path: folder.dialogPath)
        }
    }
    func stopSharing(_ folder: URL) async throws {
        try lock.withLock {
            sharingCalls.append("stop \(folder.dialogPath)")
            if let sharingError { throw sharingError }
            sharePoints[folder.dialogPath] = nil
        }
    }
    func spotlightAttributes(of url: URL) async -> [SpotlightAttribute] { lock.withLock { spotlight[url.dialogPath] ?? [] } }
    func iconImageData(from url: URL) async -> Data? {
        await MainActor.run {
            IconPickerSheet.pngData(of: NSImage(size: NSSize(width: 16, height: 16), flipped: false) { rect in
                NSColor.systemRed.setFill()
                rect.fill()
                return true
            })
        }
    }
    func systemFacts() async -> MacSystemFacts { lock.withLock { facts } }

    // MARK: Helpers

    /// Attributes of an item owned by alex:staff with mode 0644 (folders 0755).
    static func attributes(path: String, isDirectory: Bool = false, mode: UInt16? = nil, flags: UInt32 = 0, quarantine: QuarantineInfo? = nil,
                           acl: [ACLEntry] = []) -> ItemAttributes {
        ItemAttributes(path: path, isDirectory: isDirectory, isSymbolicLink: false, mode: mode ?? (isDirectory ? 0o755 : 0o644), ownerID: 501, groupID: 20,
                       ownerName: "alex", groupName: "staff", bsdFlags: flags, linkCount: 1, creationDate: nil, finderInfo: nil,
                       accessControlEntries: acl, extendedAttributeNames: quarantine == nil ? [] : [QuarantineInfo.attributeName], quarantine: quarantine,
                       whereFrom: [], folderAccess: isDirectory ? .normal : nil)
    }
}

/// The dialog fixture plus a Properties registry over a fake data source.
@MainActor
final class PropertiesFixture {
    let base: DialogFixture
    let dataSource = FakePropertiesDataSource()
    let windows: PropertiesWindows
    let panels = RecordingOpenPanels()
    var openedURLs: [URL] = []

    private init(base: DialogFixture) {
        self.base = base
        windows = PropertiesWindows(app: base.app, environment: base.environment, dataSource: dataSource, host: base.host)
        windows.openPanels = panels
        windows.openURL = { [weak self] in self?.openedURLs.append($0) }
    }

    static func make(settings: [String: SettingValue] = [:],
                     configure: (TemporaryDirectory, FakeServices) throws -> Void = { _, _ in }) async throws -> PropertiesFixture {
        PropertiesFixture(base: try await DialogFixture.make(settings: settings, configure: configure))
    }

    var app: AppModel { base.app }
    var fakes: FakeServices { base.fakes }
    var host: RecordingDialogHost { base.host }
    var fileSystem: FakeFileSystem { base.fakes.fileSystem }

    /// The path of an item under the fake home.
    func path(_ relative: String) -> String { base.url(relative).path(percentEncoded: false) }

    /// Adds a file to the fake file system.
    @discardableResult
    func file(_ relative: String, size: Int64 = 1_024, typeDescription: String? = nil, tags: [FinderTag] = [], flags: ItemFlags = [],
              modified: Date? = Date(timeIntervalSinceReferenceDate: 812_000_000), kind: ItemKind = .file) -> URL {
        fileSystem.addFile(path(relative), size: size, modified: modified, kind: kind, flags: flags, typeDescription: typeDescription, tags: tags).url
    }

    /// Adds a folder to the fake file system.
    @discardableResult
    func folder(_ relative: String) -> URL {
        fileSystem.addFolder(path(relative), modified: Date(timeIntervalSinceReferenceDate: 812_000_000)).url
    }

    /// Publishes the mounted volumes and waits until the model has them.
    func setVolumes(_ volumes: [VolumeRecord]) async throws {
        fakes.volumes.send(.volumesChanged(VolumeList(volumes: volumes)))
        try await eventuallyOnMain("volumes arrive") { self.app.volumes.volumes.count == volumes.count }
    }

    /// Opens the Properties window of `urls`.
    func open(_ urls: [URL], tab: PropertiesRequest.Tab? = nil) async throws -> PropertiesWindowController {
        guard let controller = await windows.open(PropertiesRequest(items: urls, tab: tab)) else { throw FixtureError.missingDialog }
        return controller
    }

    /// The intents the job builder received.
    var intents: [FileOperationIntent] { fakes.jobs.intents }

    /// Waits until `count` intents were built.
    func waitForIntents(_ count: Int) async throws {
        try await eventuallyOnMain("\(count) intent(s) submitted") { self.fakes.jobs.intents.count >= count }
    }

    /// Finishes every job the apply pipeline of `task` submits, one after the other, until the
    /// task ends (the pipeline submits the next job only after the previous one finished, so a
    /// single pass over the running jobs can miss the later ones).
    func finishJobs<Value: Sendable>(of task: Task<Value, Never>) async throws -> Value {
        let done = CompletionFlag()
        let watcher = Task { @MainActor in
            let value = await task.value
            done.isSet = true
            return value
        }
        try await eventuallyOnMain("a job is running") { !self.base.center.activeJobs.isEmpty || done.isSet }
        var rounds = 0
        while !done.isSet, rounds < 1_000 {
            for job in base.center.activeJobs where !job.isFinished { try await base.finish(job.id) }
            try await Task.sleep(for: .milliseconds(10))
            rounds += 1
        }
        return await watcher.value
    }

    /// Waits for the current alert of the model.
    func waitForAlert(of model: PropertiesModel) async throws -> AlertDialog {
        try await eventuallyOnMain("an alert is shown") { model.currentAlert != nil && self.host.visible.contains { $0.window === model.currentAlert?.alert.window } }
        guard let alert = model.currentAlert else { throw FixtureError.missingDialog }
        return alert
    }

    /// Answers the current alert with a button, or ⎋ for `"cancel"` when no button has that id.
    func answerAlert(_ buttonID: String, of model: PropertiesModel) async throws {
        let alert = try await waitForAlert(of: model)
        if alert.button(buttonID) != nil {
            alert.choose(buttonID)
        } else {
            #expect(alert.handleKeyEquivalent(Keys.escape))
        }
    }
}

extension FileOperationIntent {
    /// A short description for assertions.
    var summary: String {
        switch self {
        case .rename(let item, let name): "rename \(item.lastPathComponent) → \(name)"
        case .writeProperties(_, let changes): "write \(changes.map { "\($0.field.rawValue)" }.joined(separator: ","))"
        case .setAttributes(_, let changes, let scope): "attributes \(changes.map(\.field.rawValue).joined(separator: ",")) \(scope == .itemsOnly ? "itemsOnly" : "enclosed")"
        case .setPermissions: "permissions"
        case .restore: "restore"
        case .batchRename: "batchRename"
        case .newFolder: "newFolder"
        case .transfer: "transfer"
        case .job(let job): "job \(job.kind.rawValue)"
        default: "\(kind.rawValue)"
        }
    }
}

/// A synchronous forced-language scope (INSIGHTS: the async variant causes sending errors).
@MainActor
func withLanguage<T>(_ language: String, _ body: () throws -> T) rethrows -> T {
    try LocalizationOverride.$language.withValue(language) { try body() }
}

/// A flag set when a watched task ended (``PropertiesFixture/finishJobs(of:)``).
@MainActor
final class CompletionFlag {
    var isSet = false
}
