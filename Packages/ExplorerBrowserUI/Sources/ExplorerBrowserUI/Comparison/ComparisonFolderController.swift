import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// The pairs of two compared folders (CMP-002, CMP-003): one row per pair with both items around
/// the symbol of their state.
@MainActor
final class ComparisonFolderController: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let table = ComparisonTableView.make(identifier: "comparison.pairs", label: loc("comparison.pairs"))
    let model: ComparisonModel
    private unowned let context: BrowserContext
    private var style: ComparisonStyle
    private var icons: ComparisonIcons
    private var shownRows: [Int] = []
    private var isUpdatingSelection = false
    private var sizeWidth: CGFloat = 0
    private var dateWidth: CGFloat = 0
    /// Opens a row (double-click, ↩).
    var onOpen: ((Int) -> Void)?

    init(model: ComparisonModel, context: BrowserContext) {
        self.model = model
        self.context = context
        style = ComparisonStyle(context: context)
        icons = ComparisonIcons(provider: context.environment.imageProvider)
        super.init()
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.doubleAction = #selector(doubleClicked)
        icons.onLoad = { [weak self] in self?.redrawRows() }
        measure()
    }

    // MARK: Updates

    func styleChanged() {
        style = ComparisonStyle(context: context)
        measure()
        reload()
    }

    private func measure() {
        table.rowHeight = max(24 * style.scale, style.typography.lineHeight(.body) + 8).rounded()
        func width(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: style.secondaryFont]).width) }
        // The widest usual values: the last evening of a year, and sizes in bytes and megabytes.
        let sample = DateComponents(calendar: Calendar(identifier: .gregorian), year: 2028, month: 12, day: 28, hour: 22, minute: 58).date ?? Date()
        dateWidth = width(style.date(sample)) + 6
        sizeWidth = max(width(style.size(888_800_000)), width(style.size(888)), width(PropertyCatalog.descriptor(for: .size)?.title ?? "")) + 2 * ComparisonColumns.padding
    }

    func columns(width: CGFloat) -> ComparisonColumns {
        ComparisonColumns(width: width, height: table.rowHeight, sizeWidth: sizeWidth, dateWidth: dateWidth, scale: style.scale)
    }

    /// Takes over the rows, states and selection of the model.
    func update() {
        let rows = model.rows
        if rows != shownRows { reload() } else { redrawRows() }
        updateSelection()
    }

    private func reload() {
        shownRows = model.rows
        isUpdatingSelection = true
        table.reloadData()
        isUpdatingSelection = false
        updateSelection()
    }

    private func redrawRows() {
        table.enumerateAvailableRowViews { view, row in (view.view(atColumn: 0) as? ComparisonPairView).map { self.fill($0, row: row) } }
    }

    private func updateSelection() {
        let selection = model.selection
        let indexes = IndexSet(shownRows.indices.filter { selection.contains(model.tree.pairs[shownRows[$0]].relativePath) })
        guard indexes != table.selectedRowIndexes else { return }
        isUpdatingSelection = true
        table.selectRowIndexes(indexes, byExtendingSelection: false)
        isUpdatingSelection = false
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { shownRows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let identifier = NSUserInterfaceItemIdentifier("pair")
        let view = tableView.makeView(withIdentifier: identifier, owner: nil) as? ComparisonPairView ?? ComparisonPairView()
        view.identifier = identifier
        fill(view, row: row)
        return view
    }

    func tableView(_ tableView: NSTableView, typeSelectStringFor tableColumn: NSTableColumn?, row: Int) -> String? { model.pair(atRow: row)?.name }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !isUpdatingSelection else { return }
        model.select(Set(table.selectedRowIndexes.compactMap { model.pair(atRow: $0)?.relativePath }))
    }

    private func fill(_ view: ComparisonPairView, row: Int) {
        guard let pair = model.pair(atRow: row) else { return }
        view.content = ComparisonPairView.Content(
            pair: pair, state: model.state(atRow: row), isUnverified: model.isUnverified(atRow: row),
            isExpanded: pair.isContainer ? model.expanded.contains(pair.relativePath) : nil
        )
        view.controller = self
        view.setAccessibilityLabel(spokenText(row: row))
        view.setAccessibilityCustomActions(actions(row: row, pair: pair))
        view.needsDisplay = true
    }

    /// "Offer.md, right is newer. Left: 4 KB, 9/25/2026 2:03 PM. Right: …" – the pair as one sentence.
    func spokenText(row: Int) -> String {
        guard let pair = model.pair(atRow: row) else { return "" }
        let state = model.state(atRow: row)
        var parts = ["\(pair.name), \(ComparisonStyle.text(of: state))"]
        if pair.isContainer {
            parts[0] += ", " + (model.expanded.contains(pair.relativePath) ? loc("comparison.row.folderOpen") : loc("comparison.row.folderClosed"))
        } else {
            if state != .same || pair.right == nil, let left = pair.left { parts.append(loc("comparison.row.left \(style.size(left.size)) \(style.date(left.modified))")) }
            if state != .same || pair.left == nil, let right = pair.right { parts.append(loc("comparison.row.right \(style.size(right.size)) \(style.date(right.modified))")) }
            if model.isUnverified(atRow: row) { parts.append(loc("comparison.row.unverified")) }
        }
        return parts.joined(separator: ". ")
    }

    private func actions(row: Int, pair: ComparisonPair) -> [NSAccessibilityCustomAction] {
        var actions: [NSAccessibilityCustomAction] = []
        if let title = openTitle(row: row) {
            actions.append(NSAccessibilityCustomAction(name: title) { [weak self] in
                self?.onOpen?(row)
                return true
            })
        }
        for command in [CommandID.compareCopyToLeft, .compareCopyToRight] {
            actions.append(NSAccessibilityCustomAction(name: CommandCatalog.title(of: command)) { [weak self] in
                guard let self else { return false }
                if !self.table.isRowSelected(row) { self.table.selectRowIndexes([row], byExtendingSelection: false) }
                self.context.send(command, surface: .contextMenu)
                return true
            })
        }
        return actions
    }

    /// The title of what a double-click does.
    func openTitle(row: Int) -> String? {
        switch model.openAction(atRow: row) {
        case .toggle(let path): model.expanded.contains(path) ? loc("comparison.menu.closeFolder") : loc("comparison.menu.openFolder")
        case .compare: loc("comparison.menu.compare")
        case .open: loc("comparison.menu.open")
        case nil: nil
        }
    }

    // MARK: Mouse

    @objc private func clicked() {
        let row = table.clickedRow
        guard let pair = model.pair(atRow: row), pair.isContainer, let event = NSApp.currentEvent,
              let view = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ComparisonPairView else { return }
        let point = view.convert(event.locationInWindow, from: nil)
        guard view.disclosureFrames.contains(where: { $0.contains(point) }) else { return }
        toggle(pair, all: event.modifierFlags.contains(.option))
    }

    @objc private func doubleClicked() {
        let row = table.clickedRow
        guard row >= 0 else { return }
        if let event = NSApp.currentEvent, let view = table.view(atColumn: 0, row: row, makeIfNecessary: false) as? ComparisonPairView,
           view.disclosureFrames.contains(where: { $0.contains(view.convert(event.locationInWindow, from: nil)) }) { return clicked() }
        onOpen?(row)
    }

    /// Opens or closes a folder, with ⌥ every folder.
    func toggle(_ pair: ComparisonPair, all: Bool = false) {
        let expands = !model.expanded.contains(pair.relativePath)
        if all { model.setAllExpanded(expands) } else { model.setExpanded(pair.relativePath, expands) }
    }

    /// ← and → close and open the selected folders; ← on another row goes to its folder.
    func setSelectionExpanded(_ expands: Bool) {
        let folders = table.selectedRowIndexes.compactMap { model.pair(atRow: $0) }.filter { $0.isContainer && model.expanded.contains($0.relativePath) != expands }
        if !folders.isEmpty {
            for folder in folders { model.setExpanded(folder.relativePath, expands) }
        } else if !expands, let parent = model.pair(atRow: table.selectedRow)?.parent, let row = shownRows.firstIndex(of: parent) {
            table.selectRowIndexes([row], byExtendingSelection: false)
            table.scrollRowToVisible(row)
        }
    }

    // MARK: Drawing

    fileprivate func draw(_ content: ComparisonPairView.Content, in view: ComparisonPairView) {
        let columns = columns(width: view.bounds.width)
        let isEmphasized = view.backgroundStyle == .emphasized
        let pair = content.pair
        let color = isEmphasized ? Theme.selectedText : style.color(of: content.state)
        let secondary = isEmphasized ? Theme.selectedText : style.palette.secondaryText
        let iconSize = (16 * style.scale).rounded()
        let appearance = view.effectiveAppearance
        for side in ComparisonSide.allCases {
            let geometry = columns.side(side)
            guard let entry = pair.entry(side) else {
                if !isEmphasized {
                    Theme.comparisonGapFill.setFill()
                    geometry.area.fill()
                }
                continue
            }
            var x = geometry.name.minX + CGFloat(min(pair.depth, 12)) * 16 * style.scale
            let disclosure = NSRect(x: x, y: 0, width: 14 * style.scale, height: view.bounds.height)
            if let isExpanded = content.isExpanded {
                ComparisonStyle.drawSymbol(isExpanded ? "chevron.down" : "chevron.right", in: disclosure, pointSize: style.typography.pointSize(.caption) - 1,
                                           color: secondary, weight: .semibold)
            }
            x = disclosure.maxX + 2
            let iconFrame = NSRect(x: x, y: ((view.bounds.height - iconSize) / 2).rounded(), width: iconSize, height: iconSize)
            let isPackage = entry.kind == .package
            icons.image(name: entry.name, isFolder: entry.kind == .folder, isPackage: isPackage, pointSize: iconSize, scale: view.window?.backingScaleFactor ?? 2, appearance: appearance)?
                .draw(in: iconFrame, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high.rawValue])
            x = iconFrame.maxX + 6
            let isSame = content.state == .same
            ComparisonStyle.draw(FileNameCodec.display(fromPOSIX: entry.name), in: NSRect(x: x, y: 0, width: geometry.name.maxX - x - 6, height: view.bounds.height),
                                 font: style.bodyFont, color: isSame && !isEmphasized ? Theme.primaryText : color)
            guard !entry.kind.isContainer else { continue }
            if let rect = geometry.size {
                let differs = pair.left != nil && pair.right != nil && pair.left?.size != pair.right?.size
                ComparisonStyle.draw(style.size(entry.size), in: rect, font: style.secondaryFont, color: differs && !isSame ? color : secondary, alignment: .right)
            }
            if let rect = geometry.date {
                let isNewer = (content.state == .leftNewer && side == .left) || (content.state == .rightNewer && side == .right)
                ComparisonStyle.draw(style.date(entry.modified), in: rect, font: style.secondaryFont, color: isNewer ? color : secondary)
            }
        }
        ComparisonStyle.drawSymbol(ComparisonStyle.symbolName(of: content.state, isUnverified: content.isUnverified && !pair.isContainer), in: columns.center,
                                   pointSize: style.typography.pointSize(.secondary) + 1, color: color, weight: content.state == .same ? .regular : .semibold)
    }

    fileprivate func disclosureFrames(_ content: ComparisonPairView.Content, in view: NSView) -> [NSRect] {
        guard content.isExpanded != nil else { return [] }
        let columns = columns(width: view.bounds.width)
        return ComparisonSide.allCases.filter { content.pair.entry($0) != nil }.map {
            NSRect(x: columns.side($0).name.minX + CGFloat(min(content.pair.depth, 12)) * 16 * style.scale - 3, y: 0, width: 20 * style.scale, height: view.bounds.height)
        }
    }
}

/// The row of one pair.
@MainActor
final class ComparisonPairView: NSTableCellView {
    struct Content {
        var pair: ComparisonPair
        var state: ComparisonState
        var isUnverified: Bool
        /// `nil` for files.
        var isExpanded: Bool?
    }

    var content: Content?
    weak var controller: ComparisonFolderController?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    nonisolated override var isFlipped: Bool { true }
    override var backgroundStyle: NSView.BackgroundStyle { didSet { needsDisplay = true } }
    var disclosureFrames: [NSRect] { content.flatMap { controller?.disclosureFrames($0, in: self) } ?? [] }

    override func draw(_ dirtyRect: NSRect) {
        if let content { controller?.draw(content, in: self) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsDisplay = true
    }
}

/// The icons of the pairs, one per kind of file. Reading the own icon of every file would touch
/// each file of both trees.
@MainActor
final class ComparisonIcons {
    private struct Key: Hashable {
        var type: String
        var pointSize: CGFloat
        var scale: CGFloat
        var isDark: Bool
    }

    private let provider: (any ItemImageProviding)?
    private var images: [Key: NSImage] = [:]
    private var requested: Set<Key> = []
    /// An icon arrived.
    var onLoad: (() -> Void)?

    init(provider: (any ItemImageProviding)?) { self.provider = provider }

    func image(name: String, isFolder: Bool, isPackage: Bool, pointSize: CGFloat, scale: CGFloat, appearance: NSAppearance) -> NSImage? {
        let isDark = Theme.AppearanceKind(appearance).isDark
        let fileExtension = isFolder ? "" : (name as NSString).pathExtension.lowercased()
        let key = Key(type: isFolder ? "/" : fileExtension, pointSize: pointSize, scale: scale, isDark: isDark)
        if let image = images[key] { return image }
        let type = isFolder ? UTType.folder : UTType(filenameExtension: fileExtension, conformingTo: isPackage ? .package : .data) ?? .data
        let request = IconRequest(contentType: type, kind: isFolder ? .folder : isPackage ? .package : .file, pointSize: pointSize, scale: scale,
                                  appearance: isDark ? .dark : .light)
        if let provider, requested.insert(key).inserted {
            Task { [weak self] in
                guard let icon = await provider.icon(for: request) else { return }
                self?.images[key] = NSImage(cgImage: icon.cgImage, size: NSSize(width: pointSize, height: pointSize))
                self?.onLoad?()
            }
        }
        return provider?.placeholderIcon(for: request).map { NSImage(cgImage: $0.cgImage, size: NSSize(width: pointSize, height: pointSize)) }
            ?? NSImage(systemSymbolName: isFolder ? "folder" : "doc", accessibilityDescription: nil)
    }
}
