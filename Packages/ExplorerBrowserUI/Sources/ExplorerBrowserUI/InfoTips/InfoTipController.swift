import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The lines of an item's info tip (VIEW-170 … VIEW-173): "Title: value" per property of the
/// item's family (Appendix C §C.2.4), empty values omitted, the full name first when the name is
/// truncated; folders add their contents summary (VIEW-171: "Size: …" with VIEW-104, "Folders:
/// …", "Files: …" or "Empty folder"), volumes the age of a stale cached capacity (VIEW-172:
/// "Updated 7 minutes ago").
@MainActor
struct InfoTipContent: Equatable {
    /// The lines in order.
    var lines: [String]

    /// The tip text (also the VoiceOver help of the item).
    var text: String { lines.joined(separator: "\n") }

    /// Builds the tip of `item`.
    ///
    /// - Parameters:
    ///   - item: the item.
    ///   - location: the tab's location (Trash items use the Trash family).
    ///   - includesFullName: the name is truncated in the view (VIEW-173).
    ///   - formatter: the value formatter of the current settings.
    ///   - nameFormatter: the display-name rule.
    ///   - value: an extended value lookup (loaded T2/T3 values).
    ///   - volumeCapacity: the cached capacity of a volume item (VIEW-172), without I/O.
    ///   - capacityUpdated: "Updated 7 minutes ago" when the cached capacity is stale (VIEW-172).
    ///   - folderSummary: the contents summary lines of a folder (VIEW-171), when computed.
    ///   - note: a line about the item itself before its properties: "Temporary file of a
    ///     MacExplorer operation" for a foreign temp file (OPS-G011).
    static func make(for item: FileItem, in location: Location?, includesFullName: Bool, formatter: ValueFormatter,
                     nameFormatter: DisplayNameFormatter, context: PropertyValueContext,
                     value: (PropertyKey) -> PropertyValue?, volumeCapacity: VolumeCapacity?, capacityUpdated: String? = nil,
                     folderSummary: [String] = [], note: String? = nil) -> InfoTipContent {
        var lines: [String] = []
        if includesFullName { lines.append(nameFormatter.displayName(for: item)) }
        if let note { lines.append(note) }
        let family = PropertyCatalog.itemFamily(for: item, in: location)
        let keys = PropertyCatalog.properties(for: family).infoTip
        let titleContext: PropertyTitleContext = ItemFacts.isImage(item) ? .imageInfoTip : (location == .trash ? .trash : .column)
        for key in keys {
            let text: String
            switch key {
            case .freeSpace:
                guard let capacity = volumeCapacity else { continue }
                text = formatter.string(for: .size(capacity.free), key: .size, surface: .text, context: context)
            case .totalSize:
                guard let capacity = volumeCapacity else { continue }
                text = formatter.string(for: .size(capacity.total), key: .size, surface: .text, context: context)
            default:
                let propertyValue = value(key) ?? item.propertyValue(for: key, context: context)
                text = formatter.string(for: propertyValue, key: key, surface: .text, context: context)
            }
            guard !text.isEmpty else { continue }
            let title = PropertyCatalog.descriptor(for: key)?.title(in: titleContext) ?? key.rawValue
            lines.append(loc("infoTip.line \(title) \(text)"))
        }
        lines.append(contentsOf: folderSummary)
        if volumeCapacity != nil, let capacityUpdated { lines.append(capacityUpdated) }
        return InfoTipContent(lines: lines)
    }
}

/// Shows info tips for the item under the pointer or with keyboard focus (VIEW-115, VIEW-170 …
/// VIEW-173, A11Y-G046, A11Y-G103).
///
/// A borderless tool-tip panel (not `NSView.toolTip`, which cannot update while open) appears
/// after the system tool-tip delay over an item (1 s for the keyboard focus with
/// `accessibility.infoTipsForKeyboardFocus`), fills in values that load later, stays while the
/// pointer is over it and hides on scroll, key press, click, pointer exit and ⎋. Near the
/// bottom of the screen it opens above the item. `view.showInfoTips` off disables it; the
/// truncated-name expansion of the views is independent (VIEW-173).
@MainActor
final class InfoTipController {
    private unowned let context: BrowserContext
    private var panel: InfoTipPanel?
    private var showWork: Task<Void, Never>?
    private var loadWork: Task<Void, Never>?
    private var summaryWork: Task<Void, Never>?
    /// The contents summaries of folders (VIEW-171) by item, with the folder's modification
    /// date they were made for; a few are kept, so moving between items does not list again.
    private var folderSummaries: [ItemID: (modified: Date?, summary: FolderInfoSummary)] = [:]
    /// The number of contents summaries requested (tests: none for files and repeat hovers).
    private(set) var folderSummaryRequests = 0

    /// The summaries kept.
    static let folderSummaryCacheLimit = 32
    /// The item whose tip is shown or pending.
    private(set) var itemID: ItemID?
    /// The content shown.
    private(set) var content: InfoTipContent?

    init(context: BrowserContext) {
        self.context = context
    }

    /// Whether a tip is visible.
    var isShown: Bool { content != nil }

    private var policy: InfoTipPolicy { InfoTipPolicy(settings: context.settings) }

    // MARK: Triggers

    /// The pointer rests over an item (`frame` in screen coordinates); `nameIsTruncated` adds
    /// the full name as the first line.
    func pointerMoved(over id: ItemID?, frame: NSRect?, nameIsTruncated: Bool) {
        guard id != itemID || !isShown else { return }
        cancelPending()
        if isShown, id != itemID { hide() }
        guard let id, let frame, policy.showsInfoTips else { return }
        itemID = id
        let delay = context.environment.timing.toolTipDelay()
        showWork = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self else { return }
            self.show(for: id, anchor: frame, nameIsTruncated: nameIsTruncated)
        }
    }

    /// The keyboard focus came to rest on an item (A11Y-G046).
    func focusRested(on id: ItemID?, frame: NSRect?, nameIsTruncated: Bool) {
        cancelPending()
        if isShown { hide() }
        guard let id, let frame, policy.showsKeyboardTips else { return }
        itemID = id
        showWork = Task { [weak self] in
            try? await Task.sleep(for: .seconds(InteractionTiming.keyboardInfoTipDelay))
            guard !Task.isCancelled, let self else { return }
            self.show(for: id, anchor: frame, nameIsTruncated: nameIsTruncated)
        }
    }

    /// Hides the tip (scroll, key, click, pointer exit, ⎋, focus change).
    func hide() {
        cancelPending()
        loadWork?.cancel()
        loadWork = nil
        summaryWork?.cancel()
        summaryWork = nil
        content = nil
        itemID = nil
        panel?.orderOut(nil)
    }

    private func cancelPending() {
        showWork?.cancel()
        showWork = nil
    }

    // MARK: Content

    /// The tip content of an item right now (tests call it directly).
    func content(for item: FileItem, nameIsTruncated: Bool) -> InfoTipContent {
        let directory = context.tab.directory
        var capacity: VolumeCapacity?
        var updated: String?
        if item.kind == .volume, let volume = context.app.volumes.volume(mountedAt: item.url) {
            // The cached value, never a query (VIEW-172); stale values say how old they are.
            capacity = context.app.capacities.capacity(of: volume)
            updated = context.app.capacities.updatedText(of: volume)
        }
        let summary = folderSummary(of: item)?.lines(sizeUnits: context.setting(AppSettings.Keys.viewSizeUnits)) ?? []
        // A temp file of another Mac's or a crashed operation says what it is (OPS-G011); it is
        // listed dimmed like other hidden items while hidden items are shown.
        let note = context.app.operations.foreignTemporaryFileToolTip(for: item)
        return InfoTipContent.make(for: item, in: context.tab.location, includesFullName: nameIsTruncated, formatter: context.valueFormatter,
                                   nameFormatter: context.nameFormatter, context: context.valueContext,
                                   value: { key in directory?.extendedValue(of: item.id, key: key) }, volumeCapacity: capacity,
                                   capacityUpdated: updated, folderSummary: summary, note: note)
    }

    /// The contents summary of a folder computed for its current version (VIEW-171).
    func folderSummary(of item: FileItem) -> FolderInfoSummary? {
        guard let entry = folderSummaries[item.id], entry.modified == item.dateModified else { return nil }
        return entry.summary
    }

    /// Shows the tip of an item at `anchor` (screen coordinates).
    func show(for id: ItemID, anchor: NSRect, nameIsTruncated: Bool) {
        guard let item = context.item(withID: id) else { return }
        itemID = id
        let content = content(for: item, nameIsTruncated: nameIsTruncated)
        if !content.lines.isEmpty {
            self.content = content
            present(content, anchor: anchor)
        }
        loadMissingValues(of: item, anchor: anchor, nameIsTruncated: nameIsTruncated)
        loadFolderSummary(of: item, anchor: anchor, nameIsTruncated: nameIsTruncated)
    }

    /// Replaces the open tip with the item's current content.
    private func update(_ item: FileItem, anchor: NSRect, nameIsTruncated: Bool) {
        guard itemID == item.id else { return }
        let updated = content(for: item, nameIsTruncated: nameIsTruncated)
        guard !updated.lines.isEmpty else { return }
        content = updated
        present(updated, anchor: anchor)
    }

    /// Lists a folder for its tip (VIEW-171): names, and the size within 1.5 s while "Display
    /// file size information in folder tips" is on (VIEW-104). The Model never walks network
    /// folders, never enumerates dataless cloud folders and returns nothing for files, packages
    /// and virtual items. The open tip fills the lines in when they arrive.
    private func loadFolderSummary(of item: FileItem, anchor: NSRect, nameIsTruncated: Bool) {
        guard PropertyCatalog.itemFamily(for: item, in: context.tab.location) == .folder, item.kind != .package,
              !VirtualItems.isVirtual(item), folderSummary(of: item) == nil else { return }
        let app = context.app
        let modified = item.dateModified
        folderSummaryRequests += 1
        summaryWork?.cancel()
        summaryWork = Task { [weak self] in
            let summary = await app.folderInfoSummary(of: item)
            guard !Task.isCancelled, let self, let summary else { return }
            if self.folderSummaries.count >= Self.folderSummaryCacheLimit { self.folderSummaries.removeAll() }
            self.folderSummaries[item.id] = (modified, summary)
            self.update(item, anchor: anchor, nameIsTruncated: nameIsTruncated)
        }
    }

    private func present(_ content: InfoTipContent, anchor: NSRect) {
        let panel = panel ?? InfoTipPanel(environment: context.environment)
        self.panel = panel
        panel.show(text: content.text, below: anchor, typography: context.environment.typography)
    }

    /// Loads the T3 values of the tip's properties that are not loaded yet; the open tip fills
    /// them in (VIEW-170).
    private func loadMissingValues(of item: FileItem, anchor: NSRect, nameIsTruncated: Bool) {
        let family = PropertyCatalog.itemFamily(for: item, in: context.tab.location)
        let directory = context.tab.directory
        let missing = Set(PropertyCatalog.properties(for: family).infoTip.filter { key in
            guard let tier = PropertyCatalog.descriptor(for: key)?.tier, tier == .t3 else { return false }
            return directory?.extendedValue(of: item.id, key: key) == nil
        })
        guard !missing.isEmpty, let directory else { return }
        let metadata = context.app.services.metadata
        let allowsSpotlight = context.app.volumePolicy.policy(for: context.tab.location).readsSpotlightColumns
        loadWork = Task { [weak self] in
            let values = await metadata.values(for: item, keys: missing, allowsSpotlight: allowsSpotlight)
            guard !Task.isCancelled, let self, self.itemID == item.id, !values.isEmpty else { return }
            var stored = values
            for key in missing where stored[key] == nil { stored[key] = PropertyValue.none }
            directory.storeExtendedValues([item.id: stored])
            self.update(item, anchor: anchor, nameIsTruncated: nameIsTruncated)
        }
    }
}

/// The borderless tool-tip window of an info tip.
@MainActor
final class InfoTipPanel {
    private let panel: NSPanel
    private let label = NSTextField(wrappingLabelWithString: "")
    private let environment: BrowserEnvironment

    init(environment: BrowserEnvironment) {
        self.environment = environment
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 200, height: 40), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.level = .popUpMenu
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.hidesOnDeactivate = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.transient, .ignoresCycle]
        let surface = GlassSurfaceView(material: .popover, environment: environment.accessibility)
        surface.cornerRadius = 6
        label.textColor = .labelColor
        label.setAccessibilityElement(false)
        label.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(label)
        NSLayoutConstraint.activate([
            label.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
            label.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
            label.topAnchor.constraint(equalTo: container.topAnchor, constant: 5),
            label.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -5),
        ])
        surface.contentView = container
        panel.contentView = surface
    }

    /// The text shown (tests).
    var text: String { label.stringValue }

    /// The panel's frame on screen (tests).
    var frame: NSRect { panel.frame }

    /// Shows the tip below `anchor` (above it when it would leave the screen, A11Y-G103).
    func show(text: String, below anchor: NSRect, typography: Typography) {
        label.font = NSFont.toolTipsFont(ofSize: typography.pointSize(.secondary))
        label.stringValue = text
        label.preferredMaxLayoutWidth = 360
        let size = panel.contentView?.fittingSize ?? NSSize(width: 200, height: 40)
        let screen = NSScreen.screens.first { $0.frame.intersects(anchor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 10_000, height: 10_000)
        var origin = NSPoint(x: anchor.minX + 12, y: anchor.minY - size.height - 4)
        if origin.y < visible.minY { origin.y = anchor.maxY + 4 }
        origin.x = min(max(origin.x, visible.minX), visible.maxX - size.width)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFront(nil)
    }

    /// Hides the tip.
    func orderOut(_ sender: Any?) {
        panel.orderOut(sender)
    }
}
