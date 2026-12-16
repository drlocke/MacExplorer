import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// An outline of a JSON, property list or XML document (PANE-091).
public struct OutlinePreviewContent: PreviewContent {
    public var providerID: PreviewProviderID
    public var item: PreviewItem
    public var root: StructuredNode
    /// Whether the root row itself is shown (JSON arrays and objects show their members).
    public var showsRoot: Bool

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        OutlinePreviewViewController(content: self, context: context)
    }
}

/// A delimited table (PANE-091).
public struct TablePreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .table
    public var item: PreviewItem
    public var table: DelimitedTable
    public var rowLimit: Int

    /// "Showing the first 10,000 rows." when the file has more rows.
    public var limitMessage: String? {
        table.isTruncated ? loc("preview.table.limit \(rowLimit)") : nil
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        TablePreviewViewController(content: self, context: context)
    }
}

/// JSON as a collapsible tree (PANE-091).
public struct JSONPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .json
    public init() {}
    public var displayName: String { loc("preview.previewer.json") }

    /// Files above this size show the text renderer instead (the tree would be too large).
    static let treeLimit = 16 * 1024 * 1024

    public func canPreview(_ item: PreviewItem) -> Bool {
        ["json", "jsonc", "geojson", "webmanifest", "har"].contains(item.fileExtension) || item.conforms(to: .json)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let root = try await PreviewWork.shared.run { flag -> StructuredNode in
            let data = try FileProbe.readAll(of: url, maximumLength: Self.treeLimit, cancellation: flag)
            do {
                return try JSONDocumentParser.parse(data).node(key: loc("preview.structured.root"))
            } catch {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
        }
        return OutlinePreviewContent(providerID: id, item: item, root: root, showsRoot: true)
    }
}

/// XML and binary property lists as an outline (PANE-091).
public struct PropertyListPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .propertyList
    public init() {}
    public var displayName: String { loc("preview.previewer.propertyList") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        if ["plist", "stringsdict", "entitlements", "mobileconfig"].contains(item.fileExtension) { return true }
        return item.conforms(to: .propertyList) && !item.conforms(to: .xml) && item.fileExtension != "strings"
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let root = try await PreviewWork.shared.run { flag -> StructuredNode in
            let data = try FileProbe.readAll(of: url, maximumLength: 64 * 1024 * 1024, cancellation: flag)
            do {
                return try PropertyListOutline.outline(of: data)
            } catch {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
        }
        return OutlinePreviewContent(providerID: id, item: item, root: root, showsRoot: true)
    }
}

/// XML documents as an outline (PANE-091); "Source" shows the text preview.
public struct XMLPreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .xml
    public init() {}
    public var displayName: String { loc("preview.previewer.xml") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        guard !item.conforms(to: .svg), !item.conforms(to: .html), item.fileExtension != "svg" else { return false }
        return ["xml", "xsd", "xsl", "xslt", "rss", "atom", "xib", "storyboard", "xaml", "kml", "gpx", "opml", "xliff", "xlf", "nuspec", "csproj"].contains(item.fileExtension)
            || item.conforms(to: .xml)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let root = try await PreviewWork.shared.run { flag -> StructuredNode in
            let data = try FileProbe.readAll(of: url, maximumLength: 32 * 1024 * 1024, cancellation: flag)
            // An XML property list gets the property list outline.
            if PropertyListOutline.looksLikePropertyList(data), let outline = try? PropertyListOutline.outline(of: data) { return outline }
            do {
                return try XMLOutline.outline(of: data)
            } catch {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
        }
        return OutlinePreviewContent(providerID: id, item: item, root: root, showsRoot: true)
    }
}

/// CSV and TSV as a table (PANE-091).
public struct TablePreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .table
    public init() {}
    public var displayName: String { loc("preview.previewer.table") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        ["csv", "tsv", "tab", "psv"].contains(item.fileExtension) || item.conforms(to: .commaSeparatedText) || item.conforms(to: .tabSeparatedText)
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let limit = context.settings.tableRowLimit
        let ext = item.fileExtension
        let table = try await PreviewWork.shared.run { flag -> DelimitedTable in
            let data = try FileProbe.readPrefix(of: url, maximumLength: 64 * 1024 * 1024, cancellation: flag)
            let hint = FileProbe.extendedAttribute(FileProbe.textEncodingAttribute, of: url, followsLinks: true)
            guard let decoded = TextDecoder.decode(data, isTruncated: true, attributeHint: hint), !decoded.isBinary else {
                throw PreviewError.failed(ExplorerError(.corrupt, url: url))
            }
            try flag.check()
            return DelimitedTextParser.parse(decoded.text, fileExtension: ext, rowLimit: limit)
        }
        return TablePreviewContent(item: item, table: table, rowLimit: limit)
    }
}

/// G-code with its embedded thumbnail (PrusaSlicer/OrcaSlicer `; thumbnail begin` blocks in PNG,
/// JPEG or QOI); files without one show the text preview (PANE-091).
public struct GCodePreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .gcode
    public init() {}
    public var displayName: String { loc("preview.previewer.gcode") }

    public func canPreview(_ item: PreviewItem) -> Bool { ["gcode", "gco", "bgcode"].contains(item.fileExtension) }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let url = item.url
        let maximum = context.maximumPixelSize
        let image = try await PreviewWork.shared.run { flag -> CGImage? in
            // Thumbnails are written at the start of the file.
            let data = try FileProbe.readPrefix(of: url, maximumLength: 4 * 1024 * 1024, cancellation: flag)
            return Self.embeddedThumbnail(in: String(decoding: data, as: UTF8.self)).map { QOIDecoder.downsample($0, maximumPixelSize: maximum) }
        }
        guard let image else { return try await TextPreviewProvider().prepare(item, context: context) }
        let size = CGSize(width: image.width, height: image.height)
        return ImagePreviewContent(item: item, image: image, pixelSize: size, frameDelays: [], pageCount: 1, profileName: nil, hasAlpha: true,
                                   isPhoto: false, description: nil, decodedPixelSize: maximum, isRaw: false, isQOI: true)
    }

    /// The largest embedded thumbnail of G-code text.
    public static func embeddedThumbnail(in text: String) -> CGImage? {
        var best: CGImage?
        var collecting = false
        var base64 = ""
        var format = "png"
        for rawLine in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard line.hasPrefix(";") else {
                if collecting { collecting = false }
                continue
            }
            let body = line.dropFirst().trimmingCharacters(in: .whitespaces)
            if body.hasPrefix("thumbnail") && body.contains(" begin") {
                collecting = true
                base64 = ""
                let tag = body.split(separator: " ").first.map(String.init) ?? "thumbnail"
                format = tag.contains("_") ? String(tag.split(separator: "_").last ?? "png").lowercased() : "png"
                continue
            }
            if body.hasPrefix("thumbnail") && body.contains(" end") {
                collecting = false
                let data = MIMEParser.decodeBase64(Array(base64.utf8))
                var image: CGImage?
                if format == "qoi" || QOIDecoder.isQOI(data) {
                    image = try? QOIDecoder.decode(data)
                } else if let source = ImageDecoding.source(for: data) {
                    image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                }
                if let image, image.width * image.height > (best.map { $0.width * $0.height } ?? 0) { best = image }
                continue
            }
            if collecting { base64 += body }
        }
        return best
    }
}

// MARK: - Views

@MainActor
final class OutlinePreviewViewController: PreviewContentViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let content: OutlinePreviewContent
    private(set) var outlineView: NSOutlineView!
    private(set) var sourceControl: ClosureSegmentedControl!
    /// Nodes wrapped in reference boxes for `NSOutlineView` identity.
    private final class Box {
        let node: StructuredNode
        lazy var children: [Box] = node.children.map(Box.init)
        init(_ node: StructuredNode) { self.node = node }
    }
    private var root: Box!

    init(content: OutlinePreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        root = Box(content.root)
        sourceControl = ClosureSegmentedControl(labels: [loc("preview.structured.rendered"), loc("preview.structured.source")], selected: 0) { [weak self] index in
            self?.context.showSource(index == 1)
        }
        sourceControl.setAccessibilityLabel(loc("preview.structured.renderedOrSource"))
        let outline = NSOutlineView()
        outline.headerView = NSTableHeaderView()
        outline.usesAlternatingRowBackgroundColors = true
        outline.style = .plain
        outline.allowsMultipleSelection = true
        for (identifier, title, width) in [("key", loc("preview.structured.column.key"), 160.0), ("type", loc("preview.structured.column.type"), 90.0),
                                           ("value", loc("preview.structured.column.value"), 220.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            column.minWidth = 40
            outline.addTableColumn(column)
            if identifier == "key" { outline.outlineTableColumn = column }
        }
        outline.dataSource = self
        outline.delegate = self
        outline.setAccessibilityLabel(loc("preview.structured.accessibility \(content.item.displayName)"))
        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        outlineView = outline
        view = PreviewUI.column([PreviewUI.bar([sourceControl, PreviewUI.spacer()])], content: scroll)
        outline.reloadData()
        outline.expandItem(root)
    }

    override var preferredFocusView: NSView? { outlineView }

    /// The displayed rows in order (tests): key, type, value and depth.
    var visibleRows: [(key: String, type: String, value: String, level: Int)] {
        (0..<outlineView.numberOfRows).compactMap { row in
            guard let box = outlineView.item(atRow: row) as? Box else { return nil }
            return (box.node.key, box.node.kind.label, box.node.value, outlineView.level(forRow: row))
        }
    }

    /// Expands the row with a key path from the root ("Window").
    func expand(_ key: String) {
        for row in 0..<outlineView.numberOfRows {
            if let box = outlineView.item(atRow: row) as? Box, box.node.key == key { outlineView.expandItem(box) }
        }
    }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let box = item as? Box else { return content.showsRoot ? 1 : root.children.count }
        return box.children.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let box = item as? Box else { return content.showsRoot ? root! : root.children[index] }
        return box.children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? Box)?.node.children.isEmpty == false
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let box = item as? Box, let identifier = tableColumn?.identifier else { return nil }
        let field = NSTextField(labelWithString: "")
        field.lineBreakMode = .byTruncatingTail
        PreviewTextScaling.setFont(identifier.rawValue == "value" ? .monospacedSystemFont(ofSize: 11, weight: .regular) : .systemFont(ofSize: NSFont.smallSystemFontSize),
                                   of: field, factor: context.textScale)
        switch identifier.rawValue {
        case "key": field.stringValue = box.node.key
        case "type":
            field.stringValue = box.node.kind.label
            field.textColor = .secondaryLabelColor
        default:
            field.stringValue = box.node.value
            field.isSelectable = true
            field.textColor = box.node.kind.isContainer ? .secondaryLabelColor : .labelColor
        }
        let cell = NSTableCellView()
        cell.addSubview(field)
        cell.textField = field
        field.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 2),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }

    /// ⌘C copies the selected rows as "key: value" lines.
    @objc func copy(_ sender: Any?) {
        copySelection(to: .general)
    }

    /// Writes the selected rows as "key: value" lines to a pasteboard; `false` when no row is
    /// selected.
    @discardableResult
    func copySelection(to pasteboard: NSPasteboard) -> Bool {
        let lines = outlineView.selectedRowIndexes.compactMap { row -> String? in
            guard let box = outlineView.item(atRow: row) as? Box else { return nil }
            return "\(box.node.key): \(box.node.value)"
        }
        guard !lines.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
    }
}

@MainActor
final class TablePreviewViewController: PreviewContentViewController, NSTableViewDataSource, NSTableViewDelegate {
    let content: TablePreviewContent
    private(set) var tableView: NSTableView!
    private(set) var headerToggle: NSButton!
    /// Whether the first row is the header (toggle, default on).
    private(set) var firstRowIsHeader = true

    init(content: TablePreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
    }

    override func loadView() {
        headerToggle = NSButton(checkboxWithTitle: loc("preview.table.firstRowHeader"), target: self, action: #selector(toggleHeader(_:)))
        headerToggle.controlSize = .small
        headerToggle.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        headerToggle.state = .on
        let delimiterName: String = switch content.table.delimiter {
        case ";": loc("preview.table.delimiter.semicolon")
        case "\t": loc("preview.table.delimiter.tab")
        case "|": loc("preview.table.delimiter.pipe")
        default: loc("preview.table.delimiter.comma")
        }
        var top: [NSView] = [PreviewUI.bar([PreviewUI.label(delimiterName), PreviewUI.spacer(), headerToggle])]
        if let message = content.limitMessage { top.append(PreviewBannerView(symbol: "tablecells", message: message, buttons: [])) }
        let table = NSTableView()
        table.usesAlternatingRowBackgroundColors = true
        table.style = .plain
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .noColumnAutoresizing
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel(loc("preview.table.accessibility \(content.item.displayName)"))
        tableView = table
        let scroll = NSScrollView()
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        scroll.autohidesScrollers = true
        view = PreviewUI.column(top, content: scroll)
        rebuildColumns()
    }

    override var preferredFocusView: NSView? { tableView }

    @objc private func toggleHeader(_ sender: NSButton) { setFirstRowIsHeader(sender.state == .on) }

    /// Uses or stops using the first row as the column titles.
    func setFirstRowIsHeader(_ isHeader: Bool) {
        firstRowIsHeader = isHeader
        headerToggle.state = isHeader ? .on : .off
        rebuildColumns()
    }

    private var bodyRows: ArraySlice<[String]> {
        firstRowIsHeader ? content.table.rows.dropFirst() : content.table.rows[...]
    }

    /// The column titles.
    var columnTitles: [String] { tableView.tableColumns.map(\.title) }

    private func rebuildColumns() {
        for column in tableView.tableColumns { tableView.removeTableColumn(column) }
        let header = firstRowIsHeader ? content.table.rows.first ?? [] : []
        for index in 0..<content.table.columnCount {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("\(index)"))
            column.title = index < header.count && !header[index].isEmpty ? header[index] : loc("preview.table.column \(index + 1)")
            column.width = 120
            column.minWidth = 30
            tableView.addTableColumn(column)
        }
        tableView.reloadData()
    }

    func numberOfRows(in tableView: NSTableView) -> Int { bodyRows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let identifier = tableColumn?.identifier, let column = Int(identifier.rawValue) else { return nil }
        let field = (tableView.makeView(withIdentifier: identifier, owner: self) as? NSTextField) ?? {
            let field = NSTextField(labelWithString: "")
            field.identifier = identifier
            field.lineBreakMode = .byTruncatingTail
            return field
        }()
        PreviewTextScaling.setFont(.systemFont(ofSize: NSFont.smallSystemFontSize), of: field, factor: context.textScale)
        let rowValues = bodyRows[bodyRows.startIndex + row]
        field.stringValue = column < rowValues.count ? rowValues[column] : ""
        return field
    }

    /// The cell text (tests).
    func cell(row: Int, column: Int) -> String {
        let rowValues = bodyRows[bodyRows.startIndex + row]
        return column < rowValues.count ? rowValues[column] : ""
    }

    /// ⌘C copies the selected rows, tab-separated.
    @objc func copy(_ sender: Any?) {
        copySelection(to: .general)
    }

    /// Writes the selected rows tab-separated to a pasteboard; `false` when no row is selected.
    @discardableResult
    func copySelection(to pasteboard: NSPasteboard) -> Bool {
        let lines = tableView.selectedRowIndexes.map { bodyRows[bodyRows.startIndex + $0].joined(separator: "\t") }
        guard !lines.isEmpty else { return false }
        pasteboard.clearContents()
        return pasteboard.setString(lines.joined(separator: "\n"), forType: .string)
    }
}
