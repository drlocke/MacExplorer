import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation
import Observation

/// The model of one window's details pane (PANE-069 … PANE-079, DEV-124, D-48): follows the
/// active tab's selection with a 100 ms debounce, builds ``DetailsPaneContent`` from the item
/// family's property lists (Appendix C §C.2.4), loads the missing values off the main actor
/// (T2 details, T3 metadata, folder sizes, Git), keeps pending edits of the editable properties
/// and saves them as one property-writer job (PANE-075, PANE-076).
///
/// Results of an earlier selection are dropped (a generation counter), so fast selection changes
/// never show values of a previous item (PANE-071).
@MainActor
@Observable
public final class DetailsPaneModel {
    /// What the pane shows.
    public private(set) var content: DetailsPaneContent = .empty
    /// The pending edits (Save / Cancel appear while there are any).
    public private(set) var edits: [PropertyKey: DetailsPaneEdit] = [:]
    /// The message of a failed save.
    public private(set) var saveError: String?
    /// Increments with every selection the pane follows.
    public private(set) var generation = 0

    @ObservationIgnored public let windowModel: WindowModel
    @ObservationIgnored let app: AppModel
    @ObservationIgnored let dependencies: ChromeDependencies
    @ObservationIgnored let activities: ChromeActivityCenter
    @ObservationIgnored private var tracker: ObservationTracker?
    @ObservationIgnored private let debounce: Debouncer
    @ObservationIgnored private var isActive = false
    @ObservationIgnored private var selectionKey: [ItemID] = []
    @ObservationIgnored private var tabID: UUID?
    @ObservationIgnored private var items: [FileItem] = []
    @ObservationIgnored private var extended: [ItemID: [PropertyKey: PropertyValue]] = [:]
    @ObservationIgnored private var detailedItems: [ItemID: FileItem] = [:]
    @ObservationIgnored private var sizes: [URL: FolderSizeProgress] = [:]
    @ObservationIgnored private var sizeRequested: Set<URL> = []
    @ObservationIgnored private var sizeTasks: [URL: Task<Void, Never>] = [:]
    @ObservationIgnored private var sizeActivity: UUID?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var gitTask: Task<Void, Never>?
    @ObservationIgnored private var gitChangesTask: Task<Void, Never>?
    @ObservationIgnored private var gitRefreshWork: ScheduledWork?
    @ObservationIgnored private var git: GitSummary?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var sharingTask: Task<Void, Never>?
    /// The sharing lines of shared cloud items ("Shared by Anna Berg · You can make changes",
    /// DEV-070), loaded for the selected item.
    @ObservationIgnored private var cloudSharing: [ItemID: String] = [:]
    /// The SMB share names of selected folders shared from this Mac (PANE-074).
    @ObservationIgnored private var networkShares: [ItemID: String] = [:]

    /// The selection debounce (PANE-069).
    public static let debounceDelay: TimeInterval = 0.1
    /// At most this many folders of a multiple selection are summed.
    static let multipleFolderLimit = 50

    /// A model for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies, activities: ChromeActivityCenter = ChromeActivityCenter()) {
        self.windowModel = windowModel
        app = windowModel.app
        self.dependencies = dependencies
        self.activities = activities
        debounce = Debouncer(scheduler: windowModel.app.scheduler, delay: Self.debounceDelay)
    }

    isolated deinit {
        tracker?.invalidate()
        debounce.cancel()
        loadTask?.cancel()
        gitTask?.cancel()
        gitChangesTask?.cancel()
        gitRefreshWork?.cancel()
        saveTask?.cancel()
        sharingTask?.cancel()
        for task in sizeTasks.values { task.cancel() }
        activities.end(sizeActivity)
    }

    /// Starts or stops following the selection (the pane is shown or hidden).
    public func setActive(_ active: Bool) {
        guard active != isActive else { return }
        isActive = active
        if active {
            tracker = ObservationTracker.track { [weak self] in self?.observe() }
            refreshNow()
        } else {
            tracker?.invalidate()
            tracker = nil
            debounce.cancel()
            cancelLoads()
        }
    }

    /// Whether the model follows the selection.
    public var isFollowing: Bool { isActive }

    private func observe() {
        let tab = windowModel.activeTab
        _ = tab?.selection.revision
        _ = tab?.location
        _ = tab?.contents.generation
        _ = tab?.search.run?.isSettled
        _ = app.settings
        _ = app.volumes
        // Folder-size walks pause while the tab is not foreground or resources are short
        // (TABS-G12); the change is applied at once, not after the selection debounce.
        _ = tab?.activityTier
        _ = app.resources.pausesFolderSizes
        applySizePause()
        debounce.call { [weak self] in self?.refreshNow() }
    }

    // MARK: Folder-size pause (TABS-G12)

    /// Whether folder-size walks must not run now: the window's tab is not foreground (an
    /// occluded or minimized window, a hidden app) or memory or thermal pressure pauses them.
    var sizesArePaused: Bool {
        guard let tab = windowModel.activeTab else { return false }
        return tab.activityTier != .foreground || app.resources.pausesFolderSizes
    }

    /// The folders whose walk was paused before it completed (they restart when allowed).
    @ObservationIgnored private var pausedSizes: Set<URL> = []

    /// Stops the running walks while paused and restarts the paused ones afterwards.
    private func applySizePause() {
        if sizesArePaused {
            guard !sizeTasks.isEmpty else { return }
            for (url, task) in sizeTasks {
                task.cancel()
                pausedSizes.insert(url)
            }
            sizeTasks.removeAll()
            activities.end(sizeActivity)
            sizeActivity = nil
        } else if !pausedSizes.isEmpty {
            let resumed = pausedSizes
            pausedSizes.removeAll()
            for url in resumed { startSizeWalk(of: url) }
        }
    }

    /// Whether a walk is paused (tests).
    func isSizePaused(_ url: URL) -> Bool { pausedSizes.contains(url.standardizedFileURL) }

    /// Rebuilds the content now (after the debounce, and directly in tests).
    public func refreshNow() {
        let tab = windowModel.activeTab
        let selected = tab?.selection.selectedItems ?? []
        let key = selected.map(\.id)
        if key != selectionKey || tab?.id != tabID {
            selectionKey = key
            tabID = tab?.id
            generation += 1
            edits = [:]
            saveError = nil
            cancelLoads()
            extended = [:]
            detailedItems = [:]
            cloudSharing = [:]
            networkShares = [:]
            git = nil
            items = selected
            startLoads(tab: tab)
        } else {
            items = selected
        }
        rebuild()
    }

    private func cancelLoads() {
        loadTask?.cancel()
        loadTask = nil
        gitTask?.cancel()
        gitTask = nil
        sharingTask?.cancel()
        sharingTask = nil
        for task in sizeTasks.values { task.cancel() }
        sizeTasks.removeAll()
        sizeRequested.removeAll()
        pausedSizes.removeAll()
        gitChangesTask?.cancel()
        gitChangesTask = nil
        gitRefreshWork?.cancel()
        gitRefreshWork = nil
        activities.end(sizeActivity)
        sizeActivity = nil
    }

    /// Waits for the loads of the current selection (tests).
    public func waitForLoads() async {
        await loadTask?.value
        await gitTask?.value
        await sharingTask?.value
        while let task = sizeTasks.values.first { await task.value }
    }

    // MARK: Loading

    private var formatterOptions: ValueFormatter.Options {
        let settings = app.settings
        return ValueFormatter.Options(sizeUnits: settings[AppSettings.Keys.viewSizeUnits], sizeColumnFormat: .adaptive, dateFormat: settings[AppSettings.Keys.viewDateFormat],
                                      locale: LocalizationOverride.formattingLocale)
    }

    private func startLoads(tab: TabModel?) {
        guard let tab else { return }
        let current = generation
        let items = self.items
        // T2 details and T3 metadata of the first items (the header and single-item rows).
        let targets = Array(items.prefix(items.count == 1 ? 1 : 20)).filter { $0.kind != .virtual && !VirtualItems.isVirtual($0) }
        let location = tab.location
        let metadata = app.services.metadata
        let details = app.services.details
        let allowsSpotlight = app.volumePolicy.policy(for: location).readsSpotlightColumns
        let cached = targets.map { tab.directory?.extendedValues.values(of: $0.id) ?? [:] }
        for (item, values) in zip(targets, cached) where !values.isEmpty { extended[item.id] = values }
        let requests: [(FileItem, Set<PropertyKey>)] = targets.map { item in
            let family = PropertyCatalog.itemFamily(for: item, in: location)
            let keys = PropertyCatalog.properties(for: family).detailsPaneKeys.filter { key in
                guard let descriptor = PropertyCatalog.descriptor(for: key) else { return false }
                return !descriptor.isEager
            }
            // The Activity, Sharing and Related sections need these too (PANE-072 … PANE-074).
            let sectionKeys: Set<PropertyKey> = [.whereFrom, .dateDownloaded, .dateLastOpened, .sharingStatus, .sharedBy]
            return (item, Set(keys).union(DetailsPaneEditing.editableKeys).union(sectionKeys))
        }
        if !requests.isEmpty {
            loadTask = Task { [weak self] in
                for (item, keys) in requests {
                    if Task.isCancelled { return }
                    let loadedDetails = try? await details.details(of: item, keys: [.tags, .whereFrom, .cloudStatus, .linkTarget, .quarantine, .localizedName])
                    let values = await metadata.values(for: item, keys: keys, allowsSpotlight: allowsSpotlight)
                    guard let self, !Task.isCancelled, self.generation == current else { return }
                    var detailed = item
                    loadedDetails?.apply(to: &detailed)
                    self.detailedItems[item.id] = detailed
                    self.extended[item.id, default: [:]].merge(values) { _, new in new }
                    self.rebuild()
                }
            }
        }
        // The sharing facts of a shared cloud item (PANE-074, DEV-070) and the SMB share of a
        // folder shared from this Mac.
        if items.count == 1, let single = targets.first, single.url.isFileURL {
            let url = single.url
            let id = single.id
            let cloud = app.services.cloud
            let network = single.kind == .folder || single.kind == .package ? dependencies.networkSharing : nil
            if cloud != nil || network != nil {
                sharingTask = Task { [weak self] in
                    var line: String?
                    if let cloud {
                        let sharing = await cloud.sharing(of: [url])
                        line = (sharing[url] ?? sharing.values.first)?.detailsLine
                    }
                    var shareName: String?
                    if let network {
                        let key = NetworkSharedFolder.key(url.path(percentEncoded: false))
                        shareName = await network.sharedFolders().first { NetworkSharedFolder.key($0.path) == key }?.name
                    }
                    guard let self, !Task.isCancelled, self.generation == current else { return }
                    if let line { self.cloudSharing[id] = line }
                    if let shareName { self.networkShares[id] = shareName }
                    if line != nil || shareName != nil { self.rebuild() }
                }
            }
        }
        // Folder sizes: automatic on local volumes, a Calculate link on network volumes (D-48).
        let folders = items.filter { $0.kind == .folder || $0.kind == .package }.prefix(Self.multipleFolderLimit)
        for folder in folders where !isNetwork(folder.url) {
            requestSize(of: folder.url)
        }
        // Git (DEV-124): the selected folder or the current folder.
        let gitFolder: URL? = items.count == 1 && items[0].kind == .folder ? items[0].url : (items.isEmpty ? tab.folderURL : nil)
        if let provider = dependencies.gitSummaries, let gitFolder {
            gitTask = Task { [weak self] in
                let summary = await provider.summary(for: gitFolder)
                guard let self, !Task.isCancelled, self.generation == current else { return }
                self.git = summary
                self.rebuild()
            }
            // DEV-127: the Git rows follow changes of the repository, not only selection changes.
            let changes = provider.changes(for: gitFolder)
            gitChangesTask = Task { [weak self] in
                for await _ in changes {
                    guard let self, !Task.isCancelled, self.generation == current else { return }
                    self.scheduleGitRefresh(of: gitFolder, provider: provider, generation: current)
                }
            }
        }
    }

    private func scheduleGitRefresh(of folder: URL, provider: any GitSummaryProviding, generation current: Int) {
        gitRefreshWork?.cancel()
        gitRefreshWork = app.scheduler.schedule(after: StatusBarView.gitRefreshDelay) { [weak self] in
            guard let self, self.generation == current else { return }
            self.gitRefreshWork = nil
            self.gitTask?.cancel()
            self.gitTask = Task { [weak self] in
                let summary = await provider.summary(for: folder)
                guard let self, !Task.isCancelled, self.generation == current else { return }
                self.git = summary
                self.rebuild()
            }
        }
    }

    private func isNetwork(_ url: URL) -> Bool {
        app.volumes.volume(containing: url)?.volumeClass.usesNetworkPolicy ?? false
    }

    /// Starts a folder size calculation (the Calculate link, D-48); while walks are paused
    /// (TABS-G12) the folder shows "Calculating…" and its walk starts when they resume.
    public func requestSize(of url: URL) {
        guard dependencies.folderSizes != nil else { return }
        let key = url.standardizedFileURL
        guard !sizeRequested.contains(key) else { return }
        sizeRequested.insert(key)
        if sizesArePaused {
            pausedSizes.insert(key)
        } else {
            startSizeWalk(of: key)
        }
        rebuild()
    }

    private func startSizeWalk(of key: URL) {
        guard let provider = dependencies.folderSizes, sizeTasks[key] == nil else { return }
        let current = generation
        if sizeActivity == nil { sizeActivity = activities.begin(.folderSize) }
        sizeTasks[key] = Task { [weak self] in
            for await progress in provider.sizes(of: key) {
                guard let self, !Task.isCancelled, self.generation == current else { return }
                self.sizes[key] = progress
                self.rebuild()
            }
            guard let self, self.generation == current else { return }
            guard !Task.isCancelled else { return }
            self.sizeTasks[key] = nil
            if self.sizeTasks.isEmpty {
                self.activities.end(self.sizeActivity)
                self.sizeActivity = nil
            }
            self.rebuild()
        }
    }

    // MARK: Content

    private func item(_ item: FileItem) -> FileItem { detailedItems[item.id] ?? item }

    private func value(of key: PropertyKey, for item: FileItem, context: PropertyValueContext) -> PropertyValue {
        let own = self.item(item).propertyValue(for: key, context: context)
        if !own.isNone { return own }
        return extended[item.id]?[key] ?? .none
    }

    private var valueContext: PropertyValueContext { PropertyValueContext(homeDirectory: app.homeDirectory) }

    /// Rebuilds the content from the current state.
    func rebuild() {
        guard let tab = windowModel.activeTab else {
            content = .empty
            return
        }
        let formatter = ValueFormatter(options: formatterOptions)
        let built: DetailsPaneContent = switch items.count {
        case 0: nothingSelected(tab: tab, formatter: formatter)
        case 1: single(item(items[0]), tab: tab, formatter: formatter)
        default: multiple(items.map(item), tab: tab, formatter: formatter)
        }
        if built != content { content = built }
    }

    private func label(for key: PropertyKey) -> String {
        PropertyCatalog.descriptor(for: key)?.title(in: .detailsPane) ?? key.rawValue
    }

    private func nothingSelected(tab: TabModel, formatter: ValueFormatter) -> DetailsPaneContent {
        let title = tab.titleInfo.baseTitle
        var rows: [DetailsPaneContent.Row] = [DetailsPaneContent.Row(id: "itemCount", key: .itemCount, label: label(for: .itemCount), value: .text(tab.contents.counts.itemsText))]
        if case .folder(let url) = tab.location, let capacity = app.volumes.volume(containing: url)?.capacity, capacity.total > 0 {
            let free = SizeFormatter(units: formatterOptions.sizeUnits, locale: formatterOptions.locale).string(fromByteCount: capacity.free)
            rows.append(DetailsPaneContent.Row(id: "freeSpace", key: .freeSpace, label: label(for: .freeSpace), value: .text(loc("statusBar.freeSpace \(free)"))))
        }
        var sections = [DetailsPaneContent.Section(id: DetailsPaneSection.general.rawValue, title: DetailsPaneSection.general.title, rows: rows)]
        if let git { sections.append(gitSection(git, formatter: formatter)) }
        var items: [FileItem] = []
        if let url = tab.folderURL {
            items = [FileItem(url: url, name: url.lastPathComponent, displayName: title, kind: .folder)]
        }
        return DetailsPaneContent(mode: .nothingSelected,
                                  header: .init(title: title, subtitle: tab.contents.counts.itemsText, items: items, symbolName: tab.location.symbolName, canRename: false),
                                  sections: sections, actions: [], sharingStatus: nil, related: [], originalEmail: nil)
    }

    private func single(_ item: FileItem, tab: TabModel, formatter: ValueFormatter) -> DetailsPaneContent {
        let context = valueContext
        let family = PropertyCatalog.itemFamily(for: item, in: tab.location)
        let properties = PropertyCatalog.properties(for: family)
        let isReadOnly = app.volumes.volume(containing: item.url)?.isReadOnly ?? false
        let nameFormatter = DisplayNameFormatter(showsExtensions: app.settings[AppSettings.Keys.viewShowFileNameExtensions])
        let name = nameFormatter.displayName(for: item)
        var subtitleParts: [String] = []
        for key in properties.detailsPane.first(where: { $0.section == .header })?.keys ?? [] where key != .name {
            let text = rowText(key, item: item, formatter: formatter, context: context)
            if !text.isEmpty { subtitleParts.append(text) }
        }
        var sections: [DetailsPaneContent.Section] = []
        var capacityModel: CapacityBarModel?
        for group in properties.detailsPane where group.section != .header && group.section != .sharing {
            var rows: [DetailsPaneContent.Row] = []
            for key in group.keys {
                if let row = row(for: key, item: item, family: family, isReadOnly: isReadOnly, formatter: formatter, context: context) { rows.append(row) }
            }
            if group.section == .volume || (family == .volume && group.section == .general) {
                if let volume = app.volumes.volume(containing: item.url), let capacity = volume.capacity, capacity.total > 0, capacityModel == nil {
                    let model = CapacityBarModel(freeBytes: capacity.free, totalBytes: capacity.total, strictlyAvailableBytes: capacity.available,
                                                 purgeableBytes: capacity.purgeable, sizeUnits: formatterOptions.sizeUnits, locale: formatterOptions.locale)
                    capacityModel = model
                    rows.insert(DetailsPaneContent.Row(id: "capacity", key: .percentFull, label: loc("detailsPane.row.capacity"), value: .capacity(model)), at: 0)
                }
            }
            if group.section == .git, let git { rows = gitRows(git, formatter: formatter) }
            if !rows.isEmpty { sections.append(.init(id: group.section.rawValue, title: group.section.title, rows: rows)) }
        }
        if properties.detailsPane.contains(where: { $0.section == .git }) == false, family == .folder, let git {
            sections.append(gitSection(git, formatter: formatter))
        }
        if let activity = activitySection(for: item, formatter: formatter) { sections.append(activity) }
        let related = relatedItems(for: item, tab: tab)
        var content = DetailsPaneContent(mode: family == .volume ? .volume : .single,
                                         header: .init(title: name, subtitle: subtitleParts.isEmpty ? nil : subtitleParts.joined(separator: " · "), items: [item],
                                                       symbolName: VirtualItems.isVirtual(item) ? VirtualItems.symbolName(of: item) : nil,
                                                       canRename: !isReadOnly && item.kind != .virtual && item.kind != .volume && !VirtualItems.isVirtual(item)),
                                         sections: sections, actions: actions(for: [item], family: family, tab: tab),
                                         sharingStatus: sharingStatus(for: item, formatter: formatter), related: related, originalEmail: originalEmail(for: item))
        // What a search result matched (SRCH-099): its name, its contents, its properties.
        if tab.search.isActive { content.matchedIn = tab.search.matchedInText(for: item) }
        if item.isCloudOnly, let cloud = app.cloudName(of: item.url.path(percentEncoded: false)) {
            content.cloudNote = item.kind == .folder ? loc("detailsPane.cloudOnly.folder \(cloud)") : loc("detailsPane.cloudOnly.file \(cloud)")
        }
        return content
    }

    private func rowText(_ key: PropertyKey, item: FileItem, formatter: ValueFormatter, context: PropertyValueContext) -> String {
        if key == .size, item.kind == .folder || item.kind == .package {
            guard let size = sizes[item.url.standardizedFileURL] else { return "" }
            return SizeFormatter(units: formatterOptions.sizeUnits, locale: formatterOptions.locale).string(fromByteCount: size.logicalSize)
        }
        return formatter.string(for: value(of: key, for: item, context: context), key: key, surface: .text, context: context)
    }

    private func row(for key: PropertyKey, item: FileItem, family: PropertyCatalog.ItemFamily, isReadOnly: Bool, formatter: ValueFormatter,
                     context: PropertyValueContext) -> DetailsPaneContent.Row? {
        let label = label(for: key)
        let editable = DetailsPaneEditing.isEditable(key, item: item, isReadOnlyVolume: isReadOnly)
        if let edit = edits[key] {
            return DetailsPaneContent.Row(id: key.rawValue, key: key, label: label, value: Self.value(of: edit), isEditable: true,
                                          placeholder: DetailsPaneEditing.placeholder(for: key))
        }
        switch key {
        case .size where item.kind == .folder || item.kind == .package:
            let url = item.url.standardizedFileURL
            if let size = sizes[url] {
                let text = SizeFormatter(units: formatterOptions.sizeUnits, locale: formatterOptions.locale).string(fromByteCount: size.logicalSize)
                return .init(id: key.rawValue, key: key, label: label, value: size.isComplete ? .text(text) : .text(loc("detailsPane.value.calculatingSize \(text)")))
            }
            if sizeRequested.contains(url) { return .init(id: key.rawValue, key: key, label: label, value: .calculating) }
            guard dependencies.folderSizes != nil else { return nil }
            return .init(id: key.rawValue, key: key, label: label, value: isNetwork(item.url) ? .calculate : .calculating)
        case .itemCount where item.kind == .folder:
            if let size = sizes[item.url.standardizedFileURL] {
                let count = size.fileCount + size.folderCount
                return .init(id: key.rawValue, key: key, label: label, value: .text(loc("detailsPane.value.contains \(count)")))
            }
        case .tags:
            let tags = self.item(item).tags
            guard !tags.isEmpty || editable else { return nil }
            return .init(id: key.rawValue, key: key, label: label, value: .tags(tags), isEditable: editable, placeholder: DetailsPaneEditing.placeholder(for: key))
        case .rating:
            guard case .rating(let stars) = value(of: key, for: item, context: context) else {
                return editable ? .init(id: key.rawValue, key: key, label: label, value: .rating(0), isEditable: true) : nil
            }
            return .init(id: key.rawValue, key: key, label: label, value: .rating(stars), isEditable: editable)
        case .folderPath, .originalLocation:
            // The link goes to the folder of the raw path; the text abbreviates the home folder
            // ("~/Documents").
            let text = rowText(key, item: item, formatter: formatter, context: context)
            guard !text.isEmpty else { return nil }
            let path: String? = switch (key, value(of: key, for: item, context: context)) {
            case (.folderPath, _): item.url.deletingLastPathComponent().path(percentEncoded: false)
            case (_, .string(let raw)) where raw.hasPrefix("/"): raw
            default: nil
            }
            guard let path else { return .init(id: key.rawValue, key: key, label: label, value: .text(text)) }
            let folder = URL(filePath: path, directoryHint: .isDirectory)
            return .init(id: key.rawValue, key: key, label: label,
                         value: .location(PathText.abbreviated(path, home: app.homeDirectory.path(percentEncoded: false)), Location.chromeFolder(folder)))
        default:
            break
        }
        let text = rowText(key, item: item, formatter: formatter, context: context)
        guard !text.isEmpty || editable else { return nil }
        return .init(id: key.rawValue, key: key, label: label, value: .text(text), isEditable: editable, placeholder: editable ? DetailsPaneEditing.placeholder(for: key) : nil)
    }

    static func value(of edit: DetailsPaneEdit) -> DetailsPaneContent.Value {
        switch edit {
        case .text(let text): .text(text)
        case .list(let values): .text(values.joined(separator: ValueFormatter.listSeparator))
        case .tags(let tags): .tags(tags)
        case .rating(let stars): .rating(stars)
        }
    }

    private func multiple(_ items: [FileItem], tab: TabModel, formatter: ValueFormatter) -> DetailsPaneContent {
        let summary = tab.selection.summary
        let units = formatterOptions.sizeUnits
        let locale = formatterOptions.locale
        var bytes = summary.fileBytes
        var pending = summary.isPending
        for folder in items where folder.kind == .folder || folder.kind == .package {
            let url = folder.url.standardizedFileURL
            if let size = sizes[url] {
                if folder.kind == .package || folder.size == nil { bytes += size.logicalSize }
                if !size.isComplete { pending = true }
            } else if sizeRequested.contains(url) {
                pending = true
            }
        }
        var rows: [DetailsPaneContent.Row] = []
        let sizeText = SizeFormatter(units: units, locale: locale).string(fromByteCount: bytes)
        rows.append(.init(id: "size", key: .size, label: label(for: .size), value: pending ? .calculating : .text(sizeText)))
        let dates = items.compactMap(\.dateModified).sorted()
        if let first = dates.first, let last = dates.last {
            let from = formatter.string(for: .date(first), key: .dateModified, surface: .text)
            let to = formatter.string(for: .date(last), key: .dateModified, surface: .text)
            rows.append(.init(id: "dateModified", key: .dateModified, label: label(for: .dateModified), value: .text(first == last ? from : loc("detailsPane.value.range \(from) \(to)"))))
        }
        // Common values of the editable keys every selected item supports (PANE-076).
        let readOnly = items.map { app.volumes.volume(containing: $0.url)?.isReadOnly ?? false }
        let context = valueContext
        for key in DetailsPaneEditing.editableKeys where !DetailsPaneEditing.singleItemKeys.contains(key) {
            let editableEverywhere = zip(items, readOnly).allSatisfy { DetailsPaneEditing.isEditable(key, item: $0, isReadOnlyVolume: $1) }
            guard editableEverywhere else { continue }
            if let edit = edits[key] {
                rows.append(.init(id: key.rawValue, key: key, label: label(for: key), value: Self.value(of: edit), isEditable: true, placeholder: DetailsPaneEditing.placeholder(for: key)))
                continue
            }
            let value: DetailsPaneContent.Value
            if key == .tags {
                let sets = items.map { Set(self.item($0).tags.map { $0.name.lowercased() }) }
                value = sets.dropFirst().allSatisfy({ $0 == sets.first }) ? .tags(self.item(items[0]).tags) : .multipleValues
            } else {
                let texts = items.map { formatter.string(for: self.value(of: key, for: $0, context: context), key: key, surface: .text, context: context) }
                if texts.dropFirst().allSatisfy({ $0 == texts.first }) {
                    if key == .rating, case .rating(let stars) = self.value(of: key, for: items[0], context: context) {
                        value = .rating(stars)
                    } else {
                        value = key == .rating ? .rating(0) : .text(texts.first ?? "")
                    }
                } else {
                    value = .multipleValues
                }
            }
            rows.append(.init(id: key.rawValue, key: key, label: label(for: key), value: value, isEditable: true, placeholder: DetailsPaneEditing.placeholder(for: key)))
        }
        let countText = summary.count > 0 ? summary.countText : loc("detailsPane.header.selected \(items.count)")
        return DetailsPaneContent(mode: .multiple,
                                  header: .init(title: countText, subtitle: pending ? loc("detailsPane.value.calculating") : sizeText, items: Array(items.prefix(3)),
                                                symbolName: nil, canRename: false),
                                  sections: [.init(id: DetailsPaneSection.general.rawValue, title: DetailsPaneSection.general.title, rows: rows)],
                                  actions: actions(for: items, family: nil, tab: tab), sharingStatus: nil, related: [], originalEmail: nil)
    }

    // MARK: Sections

    private func gitRows(_ git: GitSummary, formatter: ValueFormatter) -> [DetailsPaneContent.Row] {
        if git.isTimedOut { return [.init(id: "git.status", label: label(for: .gitBranch), value: .text(loc("statusBar.git.timeout")))] }
        var rows: [DetailsPaneContent.Row] = [.init(id: "git.branch", key: .gitBranch, label: label(for: .gitBranch), value: .text(git.branch ?? loc("statusBar.git.detached")))]
        if git.upstream != nil || git.ahead > 0 || git.behind > 0 {
            let text = [git.upstream, "↑\(git.ahead) ↓\(git.behind)"].compactMap { $0 }.joined(separator: " ")
            rows.append(.init(id: "git.upstream", label: loc("detailsPane.git.upstream"), value: .text(text)))
        }
        if let message = git.lastCommitMessage {
            var parts = [message]
            if let author = git.lastCommitAuthor { parts.append(author) }
            if let date = git.lastCommitDate {
                let relative = RelativeDateTimeFormatter()
                relative.locale = formatterOptions.locale
                parts.append(relative.localizedString(for: date, relativeTo: app.scheduler.date))
            }
            rows.append(.init(id: "git.lastCommit", label: loc("detailsPane.git.lastCommit"), value: .text(parts.joined(separator: " · "))))
        }
        func changes(_ value: GitSummary.Changes) -> String { "+\(value.added) ~\(value.modified) −\(value.deleted)" }
        rows.append(.init(id: "git.index", label: loc("detailsPane.git.staged"), value: .text(changes(git.index))))
        rows.append(.init(id: "git.workingTree", label: loc("detailsPane.git.changes"), value: .text(changes(git.workingTree))))
        return rows
    }

    private func gitSection(_ git: GitSummary, formatter: ValueFormatter) -> DetailsPaneContent.Section {
        .init(id: DetailsPaneSection.git.rawValue, title: DetailsPaneSection.git.title, rows: gitRows(git, formatter: formatter))
    }

    /// "Downloaded from %@ on %@", "You opened this %@" (PANE-072).
    private func activitySection(for item: FileItem, formatter: ValueFormatter) -> DetailsPaneContent.Section? {
        let context = valueContext
        var rows: [DetailsPaneContent.Row] = []
        let whereFrom = formatter.string(for: value(of: .whereFrom, for: item, context: context), key: .whereFrom, surface: .text, context: context)
        if case .date(let downloaded) = value(of: .dateDownloaded, for: item, context: context), !whereFrom.isEmpty {
            let source = whereFrom.components(separatedBy: ValueFormatter.listSeparator).first ?? whereFrom
            let host = URL(string: source)?.host(percentEncoded: false) ?? source
            let date = formatter.string(for: .date(downloaded), key: .dateDownloaded, surface: .text)
            rows.append(.init(id: "activity.downloaded", label: loc("detailsPane.activity.downloadedLabel"), value: .text(loc("detailsPane.activity.downloaded \(host) \(date)"))))
        }
        if case .date(let opened) = value(of: .dateLastOpened, for: item, context: context) {
            let relative = RelativeDateTimeFormatter()
            relative.locale = formatterOptions.locale
            let text = relative.localizedString(for: opened, relativeTo: app.scheduler.date)
            rows.append(.init(id: "activity.opened", label: loc("detailsPane.activity.openedLabel"), value: .text(loc("detailsPane.activity.opened \(text)"))))
        }
        guard !rows.isEmpty else { return nil }
        return .init(id: DetailsPaneSection.activity.rawValue, title: DetailsPaneSection.activity.title, rows: Array(rows.prefix(5)))
    }

    /// Files with the same base name in the loaded folder contents (PANE-073), without I/O.
    private func relatedItems(for item: FileItem, tab: TabModel) -> [DetailsPaneContent.Related] {
        guard item.kind == .file else { return [] }
        let stem = (item.name as NSString).deletingPathExtension
        guard !stem.isEmpty else { return [] }
        let table = tab.contents.snapshot.table
        var related: [DetailsPaneContent.Related] = []
        for candidate in table.items where candidate.id != item.id && candidate.kind == .file {
            guard (candidate.name as NSString).deletingPathExtension.compare(stem, options: [.caseInsensitive]) == .orderedSame else { continue }
            related.append(.init(item: candidate, title: candidate.displayName))
            if related.count == 5 { break }
        }
        return related
    }

    private func originalEmail(for item: FileItem) -> URL? {
        let context = valueContext
        guard case .strings(let sources) = value(of: .whereFrom, for: item, context: context) else {
            if case .string(let source) = value(of: .whereFrom, for: item, context: context), source.hasPrefix("message:") { return URL(string: source) }
            return nil
        }
        return sources.first { $0.hasPrefix("message:") }.flatMap(URL.init(string:))
    }

    /// The sharing status line (PANE-074): "Shared by Anna Berg · You can make changes" for a
    /// shared cloud item (DEV-070's line), "Shared on the network as “Projects”" for a folder
    /// shared over SMB from this Mac, the provider's status, else "Not shared".
    private func sharingStatus(for item: FileItem, formatter: ValueFormatter) -> String? {
        guard item.kind != .volume, !VirtualItems.isVirtual(item) else { return nil }
        if let line = cloudSharing[item.id] { return line }
        if let share = networkShares[item.id] { return loc("detailsPane.sharing.network \(share)") }
        let context = valueContext
        let status = formatter.string(for: value(of: .sharingStatus, for: item, context: context), key: .sharingStatus, surface: .text, context: context)
        let sharedBy = formatter.string(for: value(of: .sharedBy, for: item, context: context), key: .sharedBy, surface: .text, context: context)
        if !status.isEmpty { return sharedBy.isEmpty ? status : "\(status) · \(sharedBy)" }
        return loc("detailsPane.sharing.notShared")
    }

    // MARK: Actions (PANE-070, PANE-078, PANE-079)

    /// The command context of the pane's buttons (the tab's selection).
    func commandContext(anchorRect: CGRect? = nil) -> CommandContext {
        var context = app.dispatcher.context(for: windowModel, surface: .pane)
        context.anchorRect = anchorRect
        return context
    }

    private func actions(for items: [FileItem], family: PropertyCatalog.ItemFamily?, tab: TabModel) -> [DetailsPaneContent.Action] {
        let commands: [CommandID]
        switch family {
        case .volume?: commands = [.driveEject, .fileProperties]
        case .trashItem?: commands = [.trashRestore, .fileProperties]
        case .networkHost?: commands = [.fileOpen]
        case nil: commands = [.shareShare, .fileProperties]
        default: commands = [.fileOpen, .shareShare, .fileQuickLook, .fileProperties]
        }
        let context = commandContext()
        return commands.compactMap { command in
            let state = app.dispatcher.state(of: command, in: context)
            guard !state.isHidden || command == .driveEject else { return nil }
            if command == .driveEject, !(items.first.map { app.volumes.volume(containing: $0.url)?.capabilities.isEjectable ?? false } ?? false) { return nil }
            let title: String = switch (command, family) {
            case (.fileOpen, .networkHost?): loc("detailsPane.action.connect")
            default: state.title?.text(for: command) ?? CommandCatalog.title(of: command)
            }
            let spoken = AccessibleControlLabel.removingEllipsis(title)
            let toolTip = ChromeCommands(app: app, window: windowModel).toolTip(title: spoken, command: command, formatter: dependencies.functionKeys)
            return .init(command: command, title: title, isEnabled: state.isEnabled, toolTip: toolTip)
        }
    }

    /// Performs a button's command (Share anchors to the button's rectangle in window coordinates).
    public func perform(_ command: CommandID, anchorRect: CGRect? = nil) {
        let context = commandContext(anchorRect: anchorRect)
        let dispatcher = app.dispatcher
        Task { await dispatcher.perform(command, in: context) }
    }

    /// Navigates the tab to a location value (Location, Original Location), selecting the item.
    public func navigate(to location: Location) {
        guard let tab = windowModel.activeTab else { return }
        let selecting = items.count == 1 ? [items[0].id] : []
        let openIntents = app.openIntents
        Task { await openIntents.perform(.navigate(location, selecting: selecting), in: tab) }
    }

    /// Selects a related item (PANE-073).
    public func select(_ related: DetailsPaneContent.Related) {
        guard let tab = windowModel.activeTab else { return }
        tab.selection.setSelection([related.item.id], focus: related.item.id, anchor: related.item.id, cause: .programmatic)
        tab.browserView?.reveal([related.item.id], selects: true, position: .minimal)
    }

    /// Opens the original email of a Mail attachment.
    public func openOriginalEmail() {
        guard let url = content.originalEmail else { return }
        let openIntents = app.openIntents
        let window = windowModel
        Task { await openIntents.openFiles([url], window: window) }
    }

    /// Starts renaming the selected item (double-click on the name).
    public func beginRename() {
        guard content.header.canRename else { return }
        perform(.fileRename)
    }

    // MARK: Editing (PANE-075, PANE-076)

    /// Sets a pending edit.
    public func setEdit(_ edit: DetailsPaneEdit?, for key: PropertyKey) {
        if let edit { edits[key] = edit } else { edits[key] = nil }
        saveError = nil
        rebuild()
    }

    /// Sets a pending edit from typed text.
    public func setText(_ text: String, for key: PropertyKey) {
        let known = app.stores.tags.entries.map { FinderTag(name: $0.name, color: $0.color) }
        setEdit(DetailsPaneEditing.edit(for: key, text: text, knownTags: known), for: key)
    }

    /// Whether there are unsaved edits.
    public var hasChanges: Bool { !edits.isEmpty }

    /// Discards the pending edits (Cancel, ⎋).
    public func cancelEdits() {
        edits = [:]
        saveError = nil
        rebuild()
    }

    /// Writes the pending edits into every selected file that supports them, as one job with
    /// one undo group (Save, ↩).
    public func save() {
        guard !edits.isEmpty else { return }
        let locale = LocalizationOverride.formattingLocale
        // A typed date, number or coordinate that is not valid keeps the edit and says why.
        for key in edits.keys.sorted() {
            guard let edit = edits[key], let invalid = DetailsPaneEditing.invalidValue(of: edit, for: key, locale: locale) else { continue }
            saveError = loc("detailsPane.edit.invalidValue \(invalid) \(label(for: key))")
            rebuild()
            return
        }
        let targets = items.filter { item in
            let readOnly = app.volumes.volume(containing: item.url)?.isReadOnly ?? false
            return edits.keys.allSatisfy { DetailsPaneEditing.isEditable($0, item: item, isReadOnlyVolume: readOnly) }
        }.map(\.url)
        var coordinate: (latitude: Double?, longitude: Double?) = (nil, nil)
        if items.count == 1 {
            let context = valueContext
            if case .number(let latitude) = value(of: .latitude, for: items[0], context: context) { coordinate.latitude = latitude }
            if case .number(let longitude) = value(of: .longitude, for: items[0], context: context) { coordinate.longitude = longitude }
        }
        guard !targets.isEmpty, let intent = Self.intent(targets: targets, edits: edits, locale: locale, coordinate: coordinate) else { return }
        edits = [:]
        let origin = OperationOrigin(windowID: windowModel.id, tabID: windowModel.activeTab?.id, selectsResults: false, renamesResult: false)
        let operations = app.operations
        let metadata = app.services.metadata
        let current = generation
        saveTask = Task { [weak self] in
            let state = await operations.perform(intent, origin: origin)
            for url in targets { metadata.invalidate(url) }
            guard let self, self.generation == current else { return }
            if let failure = state?.failure {
                self.saveError = failure.error.message
            } else if let failures = state?.outcome?.failures, let first = failures.first {
                self.saveError = first.error.message
            }
            self.detailedItems = [:]
            self.extended = [:]
            self.selectionKey = []
            self.refreshNow()
        }
        rebuild()
    }

    /// Waits for the last save (tests).
    public func waitForSave() async {
        await saveTask?.value
    }

    /// The property-writer job of edits (`nil` when no edit maps to a change). `coordinate` is
    /// the item's current position: an edit of one coordinate keeps the other.
    static func intent(targets: [URL], edits: [PropertyKey: DetailsPaneEdit], locale: Locale = LocalizationOverride.formattingLocale,
                       coordinate: (latitude: Double?, longitude: Double?) = (nil, nil)) -> FileOperationIntent? {
        func list(_ text: String) -> [String] { text.split(separator: ";").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        func text(_ key: PropertyKey) -> String? {
            switch edits[key] {
            case .text(let text)?: text.trimmingCharacters(in: .whitespaces)
            case .list(let values)?: values.joined(separator: "; ")
            default: nil
            }
        }
        var keys = edits.keys.sorted()
        // Latitude and longitude form one position (one change).
        if keys.contains(.longitude), !keys.contains(.latitude) { keys.append(.latitude) }
        keys.removeAll { $0 == .longitude }
        let intent: FileOperationIntent = .writeProperties(targets: targets, changes: keys.compactMap { key in
            switch (key, edits[key]) {
            case (.dateTaken, .text(let value)?):
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return .dateTaken(nil) }
                return DetailsPaneEditing.date(from: trimmed, locale: locale).map { .dateTaken($0) }
            case (.latitude, _):
                let latitudeText = text(.latitude)
                let longitudeText = text(.longitude)
                if latitudeText?.isEmpty == true || longitudeText?.isEmpty == true { return .location(nil) }
                let latitude = latitudeText.map { DetailsPaneEditing.degrees(from: $0, locale: locale) } ?? coordinate.latitude
                let longitude = longitudeText.map { DetailsPaneEditing.degrees(from: $0, locale: locale) } ?? coordinate.longitude
                guard let latitude, let longitude else { return nil }
                return .location(.init(latitude: latitude, longitude: longitude))
            case (.artist, .list(let values)?): return .artist(values)
            case (.artist, .text(let value)?): return .artist(list(value))
            case (.composer, .list(let values)?): return .composer(values)
            case (.composer, .text(let value)?): return .composer(list(value))
            case (.albumArtist, _), (.album, _), (.genre, _):
                let value = text(key) ?? ""
                let optional: String? = value.isEmpty ? nil : value
                switch key {
                case .albumArtist: return .albumArtist(optional)
                case .album: return .album(optional)
                default: return .genre(optional)
                }
            case (.year, .text(let value)?):
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return .year(nil) }
                return Int(trimmed).map { .year($0) }
            case (.track, .text(let value)?):
                let trimmed = value.trimmingCharacters(in: .whitespaces)
                if trimmed.isEmpty { return .track(nil) }
                let parts = trimmed.split(separator: "/").map { $0.trimmingCharacters(in: .whitespaces) }
                guard let number = parts.first.flatMap({ Int($0) }), number > 0 else { return nil }
                let total = parts.count > 1 ? Int(parts[1]) : nil
                return .track(.init(number: number, total: total))
            case (.tags, .tags(let tags)?): return .tags(tags)
            case (.comments, .text(let text)?): return .finderComment(text.isEmpty ? nil : text)
            case (.rating, .rating(let stars)?): return .rating(stars == 0 ? nil : stars)
            case (.title, .text(let text)?): return .title(text.isEmpty ? nil : text)
            case (.subject, .text(let text)?): return .subject(text.isEmpty ? nil : text)
            case (.authors, .list(let values)?): return .authors(values)
            case (.keywords, .list(let values)?): return .keywords(values)
            case (.authors, .text(let text)?): return .authors(list(text))
            case (.keywords, .text(let text)?): return .keywords(list(text))
            default: return nil
            }
        })
        guard case .writeProperties(_, let changes) = intent, !changes.isEmpty else { return nil }
        return intent
    }
}
