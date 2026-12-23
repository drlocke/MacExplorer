import ExplorerCore
import ExplorerOperations
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The menu facts of items that depend on settings, Launch Services or the files themselves
/// (CMD-196, CMD-270, CMD-271, CMD-278, CMD-279, DEV-130):
///
/// - `editorConfigured`: every target is a file whose type has an editor in
///   `integrations.editors` (Edit with TextEdit, Edit with Preview).
/// - `aiEligibleType`: `integrations.ai.enabled` is on and an AI action applies to the targets
///   (JPEG, PNG, HEIC, TIFF and WebP images; one PDF, RTF, Office, text, Markdown, HTML or source
///   document), unless every applicable action is turned off.
/// - `allFilesShareAnApp`: several files that one app opens (Open With ▸ of several files).
/// - `inApplicationsFolder`: one app inside `/Applications` or `~/Applications` (Uninstall).
/// - `universalAppOnAppleSilicon`: one universal app on a Mac with Apple silicon (Open Using
///   Rosetta).
/// - `partialCopy` / `finderPartialCopy`: a target is the top-level folder of an interrupted
///   MacExplorer copy (Resume Copy) or an item Finder marks as busy (Resume in Finder, OPS-G012).
/// - `mobileDevice`: the one target is an iPhone or iPad (Show in Finder, DEV-029).
///
/// Validation never blocks: settings facts are computed at once, Launch Services and bundle
/// lookups run off the main actor and are cached; ``prepare(_:)`` awaits them, so a context menu
/// that is about to open (or a test) can wait until every fact is known.
public final class ItemFactsProvider {
    private unowned let app: AppModel
    private var sharedApplicationCache: [String: Bool] = [:]
    private var universalCache: [String: Bool] = [:]
    private var lookups: [String: Task<Void, Never>] = [:]
    private var partialCopyCache: [String: (state: PartialCopyState, checkedAt: TimeInterval)] = [:]

    /// The number of cached lookups kept before the caches start over.
    static let cacheLimit = 256

    /// Whether this Mac has Apple silicon (Open Using Rosetta only exists there).
    public var isAppleSilicon: Bool = ItemFactsProvider.hostHasAppleSilicon
    /// Whether an app bundle contains both an Apple silicon and an Intel executable; runs off the
    /// main actor (tests inject their own).
    public var isUniversalApplication: @Sendable (URL) async -> Bool = ItemFactsProvider.bundleIsUniversal
    /// Reads the partial-copy markers of an item off the main actor (OPS-G012).
    public var partialCopyProbe: @Sendable (URL) async -> PartialCopyState = ItemFactsProvider.probePartialCopy

    /// The partial-copy state of an item (OPS-G012).
    public enum PartialCopyState: Hashable, Sendable {
        /// A complete item.
        case complete
        /// The top-level folder of an interrupted MacExplorer copy, with its operation.
        case macExplorer(UUID)
        /// An item Finder marks as busy (a Finder copy that did not finish).
        case finder
    }

    /// How many targets are checked for partial copies (menus of large selections stay fast).
    static let partialCopyItemLimit = 32
    /// How long a partial-copy answer is reused (a resumed copy clears the marker).
    static let partialCopyLifetime: TimeInterval = 5

    init(app: AppModel) {
        self.app = app
    }

    // MARK: Facts

    /// The facts that hold for `items` now (lookups that are still running are left out and
    /// started).
    public func facts(for items: [FileItem]) -> Set<MenuLayout.Fact> {
        guard !items.isEmpty else { return [] }
        let settings = app.settings
        var facts: Set<MenuLayout.Fact> = []
        if Self.editorConfigured(items, editors: settings[AppSettings.Keys.integrationsEditors]) { facts.insert(.editorConfigured) }
        if settings[AppSettings.Keys.integrationsAiEnabled],
           !Self.applicableAIActions(items, disabled: Set(settings[AppSettings.Keys.integrationsAiDisabledActions])).isEmpty {
            facts.insert(.aiEligibleType)
        }
        if let key = sharedApplicationKey(items) {
            if Self.haveOneType(items) {
                facts.insert(.allFilesShareAnApp)
            } else if let shared = sharedApplicationCache[key] {
                if shared { facts.insert(.allFilesShareAnApp) }
            } else {
                startSharedApplicationLookup(items, key: key)
            }
        }
        // DEV-029: an iPhone's or iPad's app documents are reached through Finder.
        if items.count == 1, let item = items.first, case .location(.device(let id, ""))? = VirtualItems.target(of: item),
           let device = app.devices.device(id), device.kind == .iPhone || device.kind == .iPad {
            facts.insert(.mobileDevice)
        }
        for item in items.prefix(Self.partialCopyItemLimit) where Self.mayBePartialCopy(item) {
            switch partialCopyState(of: item) {
            case .macExplorer?: facts.insert(.partialCopy)
            case .finder?: facts.insert(.finderPartialCopy)
            case .complete?, nil: break
            }
        }
        if items.count == 1, let item = items.first, Self.isApplication(item) {
            if isInApplicationsFolder(item.url) { facts.insert(.inApplicationsFolder) }
            // An app that is only in the cloud is not downloaded to look at its executable (DEV-067).
            if isAppleSilicon, !item.flags.contains(.dataless) {
                let key = Self.universalKey(item.url)
                if let universal = universalCache[key] {
                    if universal { facts.insert(.universalAppOnAppleSilicon) }
                } else {
                    startUniversalLookup(item.url, key: key)
                }
            }
        }
        return facts
    }

    /// Resolves the facts that need lookups for `items` (Launch Services, the app's executable)
    /// and waits for them; the next ``facts(for:)`` has them.
    public func prepare(_ items: [FileItem]) async {
        _ = facts(for: items)
        var keys: [String] = []
        if let key = sharedApplicationKey(items) { keys.append("shared:" + key) }
        if items.count == 1, let item = items.first, Self.isApplication(item) { keys.append("universal:" + Self.universalKey(item.url)) }
        for item in items.prefix(Self.partialCopyItemLimit) where Self.mayBePartialCopy(item) { keys.append("partial:" + item.url.modelPath) }
        for key in keys {
            if let task = lookups[key] { await task.value }
        }
    }

    // MARK: Partial copies (OPS-G012)

    /// The partial-copy state of an item: `nil` while it is being read (the read starts; the
    /// next call or ``prepare(_:)`` has it). The "Partial copy" badge and Resume Copy use it.
    public func partialCopyState(of item: FileItem) -> PartialCopyState? {
        guard Self.mayBePartialCopy(item) else { return .complete }
        let key = item.url.modelPath
        if let cached = partialCopyCache[key], app.scheduler.now - cached.checkedAt < Self.partialCopyLifetime { return cached.state }
        startPartialCopyLookup(item.url, key: key)
        return partialCopyCache[key]?.state
    }

    /// The badge of a partial copy ("Partial copy" / "Partial copy (Finder)"), `nil` for complete
    /// items and while the state is being read.
    public func partialCopyBadge(of item: FileItem) -> String? {
        switch partialCopyState(of: item) {
        case .macExplorer?: OperationRecovery.partialCopyBadge(isFinderCopy: false)
        case .finder?: OperationRecovery.partialCopyBadge(isFinderCopy: true)
        case .complete?, nil: nil
        }
    }

    /// Forgets the partial-copy answers (a copy was resumed or finished).
    public func invalidatePartialCopies() {
        partialCopyCache.removeAll()
    }

    /// Only real items can carry the markers.
    nonisolated static func mayBePartialCopy(_ item: FileItem) -> Bool {
        item.kind != .virtual && item.kind != .archiveEntry && item.archivePath == nil && item.url.isFileURL && !VirtualItems.isVirtual(item)
    }

    private func startPartialCopyLookup(_ url: URL, key: String) {
        let lookupKey = "partial:" + key
        guard lookups[lookupKey] == nil else { return }
        let probe = partialCopyProbe
        lookups[lookupKey] = Task { [weak self] in
            let state = await probe(url)
            guard let self else { return }
            if self.partialCopyCache.count >= Self.cacheLimit { self.partialCopyCache.removeAll() }
            self.partialCopyCache[key] = (state, self.app.scheduler.now)
            self.lookups[lookupKey] = nil
        }
    }

    private nonisolated static let partialCopyQueue = DispatchQueue(label: "de.macexplorer.model.partialCopies")

    /// Reads MacExplorer's partial-copy attribute and Finder's busy markers on a private queue.
    nonisolated static let probePartialCopy: @Sendable (URL) async -> PartialCopyState = { url in
        await withCheckedContinuation { continuation in
            partialCopyQueue.async {
                if let operationID = OperationRecovery.partialCopyOperationID(of: url) {
                    continuation.resume(returning: .macExplorer(operationID))
                } else if BusyItemDetector.hasFinderBusyMarker(url) {
                    continuation.resume(returning: .finder)
                } else {
                    continuation.resume(returning: .complete)
                }
            }
        }
    }

    // MARK: Rules

    /// Whether every item is a file with an editor configured for its type (CMD-270).
    nonisolated static func editorConfigured(_ items: [FileItem], editors: [String: String]) -> Bool {
        let types = editors.compactMap { key, value in value.isEmpty ? nil : UTType(key) }
        guard !types.isEmpty else { return false }
        return items.allSatisfy { item in
            guard item.kind == .file, let type = contentType(of: item) else { return false }
            return types.contains { type.conforms(to: $0) }
        }
    }

    /// The AI actions that apply to the items (the rules of `AIActionsCatalog`, without file
    /// access: the items' content types come from their listing).
    nonisolated static func applicableAIActions(_ items: [FileItem], disabled: Set<AppSettings.AIActionID>) -> [AppSettings.AIActionID] {
        guard !items.isEmpty, items.allSatisfy({ $0.kind == .file }) else { return [] }
        let types = items.map(contentType(of:))
        let single = items.count == 1
        let allImages = types.allSatisfy { type in
            guard let type else { return false }
            return BackgroundActions.supportedTypes.contains { type.conforms(to: $0) }
        }
        var actions: [AppSettings.AIActionID] = []
        if allImages {
            actions.append(.removeBackground)
            if single { actions += [.blurBackground, .visualLookUp] }
        } else if single, let type = types.first ?? nil, DocumentTextKind.kind(of: type) != nil {
            actions += [.summarize, .askAboutFile]
        }
        return actions.filter { !disabled.contains($0) }
    }

    /// Whether every item has the same content type (one type always shares its default app).
    nonisolated static func haveOneType(_ items: [FileItem]) -> Bool {
        Set(items.map(typeKey)).count == 1
    }

    /// Whether an item is an application bundle.
    nonisolated static func isApplication(_ item: FileItem) -> Bool {
        guard item.kind == .package || item.isFolderLike else { return false }
        if item.url.pathExtension.lowercased() == "app" { return true }
        return item.contentType?.conforms(to: .applicationBundle) ?? false
    }

    /// The content type of an item (listed, else from its extension).
    nonisolated static func contentType(of item: FileItem) -> UTType? {
        item.contentType ?? UTType(filenameExtension: (item.name as NSString).pathExtension)
    }

    /// Whether an app lies inside `/Applications` or the user's `~/Applications` (CMD-278:
    /// Uninstall instead of Move to Trash; the system's own apps live in /System/Applications).
    func isInApplicationsFolder(_ url: URL) -> Bool {
        let path = Location.canonicalPath(url.modelPath)
        let roots = ["/Applications", Location.canonicalPath(app.homeDirectory.appending(component: "Applications").modelPath)]
        return roots.contains { Location.path(path, isInside: $0) && path != $0 }
    }

    // MARK: Lookups

    private func sharedApplicationKey(_ items: [FileItem]) -> String? {
        guard items.count > 1, items.allSatisfy({ $0.kind == .file || $0.kind == .package }) else { return nil }
        let types = Set(items.map(Self.typeKey))
        return types.sorted().joined(separator: ",")
    }

    /// The cache key of an item's type (its content type, else its extension).
    private nonisolated static func typeKey(_ item: FileItem) -> String {
        contentType(of: item)?.identifier ?? ("ext:" + (item.name as NSString).pathExtension.lowercased())
    }

    private nonisolated static func universalKey(_ url: URL) -> String { url.modelPath }

    private func startSharedApplicationLookup(_ items: [FileItem], key: String) {
        let lookupKey = "shared:" + key
        guard lookups[lookupKey] == nil else { return }
        let urls = items.map(\.url)
        let applications = app.services.applications
        lookups[lookupKey] = Task { [weak self] in
            let list = await applications.openWithList(for: urls)
            guard let self else { return }
            if self.sharedApplicationCache.count >= Self.cacheLimit { self.sharedApplicationCache.removeAll() }
            self.sharedApplicationCache[key] = !list.entries.isEmpty
            self.lookups[lookupKey] = nil
        }
    }

    private func startUniversalLookup(_ url: URL, key: String) {
        let lookupKey = "universal:" + key
        guard lookups[lookupKey] == nil else { return }
        let probe = isUniversalApplication
        lookups[lookupKey] = Task { [weak self] in
            let universal = await probe(url)
            guard let self else { return }
            if self.universalCache.count >= Self.cacheLimit { self.universalCache.removeAll() }
            self.universalCache[key] = universal
            self.lookups[lookupKey] = nil
        }
    }

    // MARK: System facts

    /// Whether the Mac has Apple silicon (also when this process runs under Rosetta).
    nonisolated static var hostHasAppleSilicon: Bool {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("hw.optional.arm64", &value, &size, nil, 0) == 0 else { return false }
        return value == 1
    }

    /// Whether a bundle's executable has both arm64 and x86_64 slices (read on a private queue,
    /// never on the cooperative pool).
    nonisolated static let bundleIsUniversal: @Sendable (URL) async -> Bool = { url in
        await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.model.bundleArchitectures").async {
                let architectures = withIOPolicy(.doNotMaterialize) { Set((Bundle(url: url)?.executableArchitectures ?? []).map(\.intValue)) }
                let universal = architectures.contains(NSBundleExecutableArchitectureARM64) && architectures.contains(NSBundleExecutableArchitectureX86_64)
                continuation.resume(returning: universal)
            }
        }
    }
}
