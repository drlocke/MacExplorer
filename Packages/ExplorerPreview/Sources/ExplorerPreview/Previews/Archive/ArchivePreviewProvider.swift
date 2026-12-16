import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// One node of an archive's tree (PANE-093).
public final class ArchiveTreeNode: Sendable {
    public let name: String
    public let path: String
    public let isDirectory: Bool
    public let size: Int64?
    public let compressedSize: Int64?
    public let dateModified: Date?
    public let isEncrypted: Bool
    public let children: [ArchiveTreeNode]

    init(name: String, path: String, isDirectory: Bool, size: Int64?, compressedSize: Int64?, dateModified: Date?, isEncrypted: Bool,
         children: [ArchiveTreeNode]) {
        self.name = name
        self.path = path
        self.isDirectory = isDirectory
        self.size = size
        self.compressedSize = compressedSize
        self.dateModified = dateModified
        self.isEncrypted = isEncrypted
        self.children = children
    }

    /// The number of nodes below this one.
    public var descendantCount: Int { children.reduce(0) { $0 + 1 + $1.descendantCount } }

    /// The child with a name.
    public func child(_ name: String) -> ArchiveTreeNode? { children.first { $0.name == name } }

    /// Builds the tree of a listing; folders that only appear in paths are created, folders
    /// come first and names are in natural order.
    public static func tree(of contents: ArchiveContents, locale: Locale = LocalizationOverride.formattingLocale) -> ArchiveTreeNode {
        final class Builder {
            var entry: ArchiveEntry?
            var children: [String: Builder] = [:]
        }
        let root = Builder()
        for entry in contents.entries {
            let components = entry.path.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." }
            guard !components.isEmpty else { continue }
            var node = root
            for component in components {
                if let existing = node.children[component] {
                    node = existing
                } else {
                    let child = Builder()
                    node.children[component] = child
                    node = child
                }
            }
            node.entry = entry
        }
        let compare = NaturalCompare(locale: locale)
        func build(_ builder: Builder, name: String, path: String) -> ArchiveTreeNode {
            let children = builder.children.map { build($0.value, name: $0.key, path: path.isEmpty ? $0.key : path + "/" + $0.key) }
                .sorted { lhs, rhs in
                    if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
                    return compare.compare(lhs.name, rhs.name) == .orderedAscending
                }
            let entry = builder.entry
            let isDirectory = entry?.isDirectory ?? true || !builder.children.isEmpty
            return ArchiveTreeNode(name: name, path: path, isDirectory: isDirectory, size: isDirectory ? nil : entry?.size,
                                   compressedSize: isDirectory ? nil : entry?.compressedSize, dateModified: entry?.dateModified,
                                   isEncrypted: entry?.isEncrypted ?? false, children: children)
        }
        return build(root, name: contents.archiveURL.lastPathComponent, path: "")
    }
}

/// An archive's listing (PANE-093).
public struct ArchivePreviewContent: PreviewContent {
    public let providerID: PreviewProviderID = .archive
    public var item: PreviewItem
    public var root: ArchiveTreeNode
    /// Files and folders in the archive.
    public var itemCount: Int
    public var uncompressedSize: Int64
    public var compressedSize: Int64?
    public var hasEncryptedNames: Bool
    public var hasEncryptedEntries: Bool

    /// "%lld items, %@ (compressed %@)".
    public func totalsText(sizeFormatter: SizeFormatter = SizeFormatter(locale: LocalizationOverride.formattingLocale)) -> String {
        let size = sizeFormatter.string(fromByteCount: uncompressedSize)
        let items = loc("preview.archive.items \(itemCount)")
        if let compressedSize {
            let compressed = sizeFormatter.string(fromByteCount: compressedSize)
            return loc("preview.archive.totals.compressed \(items) \(size) \(compressed)")
        }
        return loc("preview.archive.totals \(items) \(size)")
    }

    @MainActor
    public func makeViewController(context: PreviewViewContext) -> PreviewContentViewController {
        ArchivePreviewViewController(content: self, context: context)
    }
}

/// Zip, 7z, rar, tar and compressed tar archives through the injected `ArchiveListing`
/// (ExplorerFileSystem `ArchiveReader`, PANE-093).
public struct ArchivePreviewProvider: PreviewProvider {
    public let id: PreviewProviderID = .archive
    public let listing: any ArchiveListing
    public init(listing: any ArchiveListing) { self.listing = listing }
    public var displayName: String { loc("preview.previewer.archive") }

    public func canPreview(_ item: PreviewItem) -> Bool {
        guard let format = ArchiveFormat(fileName: item.url.lastPathComponent) else { return item.conforms(to: .archive) && item.fileExtension == "zip" }
        switch format {
        case .zip, .sevenZip, .tar, .tarGzip, .tarBzip2, .tarXz, .tarZstandard, .rar, .iso, .cab: return true
        case .gzip, .bzip2, .xz: return false
        }
    }

    public func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let contents: ArchiveContents
        do {
            contents = try await listing.contents(of: item.url, password: nil)
        } catch let error as ExplorerError {
            if case .archiveError(.encryptionUnsupported) = error.kind {
                return ArchivePreviewContent(item: item, root: ArchiveTreeNode.tree(of: ArchiveContents(archiveURL: item.url, format: .sevenZip, entries: [])),
                                             itemCount: 0, uncompressedSize: 0, compressedSize: nil, hasEncryptedNames: true, hasEncryptedEntries: true)
            }
            throw PreviewError.failed(error)
        }
        try Task.checkCancellation()
        let root = ArchiveTreeNode.tree(of: contents)
        let size = contents.entries.filter { !$0.isDirectory }.reduce(Int64(0)) { $0 + ($1.size ?? 0) }
        return ArchivePreviewContent(item: item, root: root, itemCount: root.descendantCount, uncompressedSize: size,
                                     compressedSize: contents.compressedSize, hasEncryptedNames: contents.hasEncryptedNames,
                                     hasEncryptedEntries: contents.entries.contains { $0.isEncrypted })
    }
}

@MainActor
final class ArchivePreviewViewController: PreviewContentViewController, NSOutlineViewDataSource, NSOutlineViewDelegate {
    let content: ArchivePreviewContent
    private(set) var outlineView: NSOutlineView!
    private(set) var totalsLabel: NSTextField!
    private(set) var extractButton: ClosureButton!
    private let sizes = SizeFormatter(locale: LocalizationOverride.formattingLocale)
    private let dates = DateFormatter()

    init(content: ArchivePreviewContent, context: PreviewViewContext) {
        self.content = content
        super.init(context: context)
        dates.locale = LocalizationOverride.formattingLocale
        dates.dateStyle = .short
        dates.timeStyle = .short
    }

    override func loadView() {
        totalsLabel = PreviewUI.label(content.totalsText())
        extractButton = PreviewUI.button(loc("preview.archive.extractAll")) { [weak self] in
            guard let self else { return }
            self.context.extractAll(self.content.item.url)
        }
        extractButton.controlSize = .small
        var top: [NSView] = [PreviewUI.bar([totalsLabel, PreviewUI.spacer(), extractButton])]
        if content.hasEncryptedNames {
            top.append(PreviewBannerView(symbol: "lock", message: loc("preview.archive.encryptedNames"), buttons: []))
        } else if content.hasEncryptedEntries {
            top.append(PreviewBannerView(symbol: "lock", message: loc("preview.archive.encryptedEntries"), buttons: []))
        }
        let outline = NSOutlineView()
        outline.headerView = NSTableHeaderView()
        outline.usesAlternatingRowBackgroundColors = true
        outline.style = .plain
        for (identifier, title, width) in [("name", loc("preview.archive.column.name"), 200.0), ("size", loc("preview.archive.column.size"), 80.0),
                                           ("date", loc("preview.archive.column.dateModified"), 130.0)] {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(identifier))
            column.title = title
            column.width = width
            outline.addTableColumn(column)
            if identifier == "name" { outline.outlineTableColumn = column }
        }
        outline.dataSource = self
        outline.delegate = self
        outline.setAccessibilityLabel(loc("preview.archive.accessibility \(content.item.displayName)"))
        let scroll = NSScrollView()
        scroll.documentView = outline
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        outlineView = outline
        view = PreviewUI.column(top, content: scroll)
    }

    override var preferredFocusView: NSView? { outlineView }

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        ((item as? ArchiveTreeNode) ?? content.root).children.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        ((item as? ArchiveTreeNode) ?? content.root).children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? ArchiveTreeNode)?.children.isEmpty == false
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? ArchiveTreeNode, let identifier = tableColumn?.identifier else { return nil }
        let cell = NSTableCellView()
        let field = NSTextField(labelWithString: "")
        field.lineBreakMode = .byTruncatingMiddle
        PreviewTextScaling.setFont(.systemFont(ofSize: NSFont.smallSystemFontSize), of: field, factor: context.textScale)
        cell.addSubview(field)
        cell.textField = field
        field.translatesAutoresizingMaskIntoConstraints = false
        switch identifier.rawValue {
        case "name":
            let icon = NSImageView()
            let type: UTType = node.isDirectory ? .folder : (UTType(filenameExtension: (node.name as NSString).pathExtension) ?? .data)
            icon.image = NSWorkspace.shared.icon(for: type)
            icon.setAccessibilityElement(false)
            cell.addSubview(icon)
            cell.imageView = icon
            icon.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                icon.leadingAnchor.constraint(equalTo: cell.leadingAnchor),
                icon.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                icon.widthAnchor.constraint(equalToConstant: 16),
                icon.heightAnchor.constraint(equalToConstant: 16),
                field.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4),
            ])
            field.stringValue = node.isEncrypted ? loc("preview.archive.encryptedEntry \(node.name)") : node.name
        case "size":
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor).isActive = true
            field.alignment = .right
            field.stringValue = node.size.map { sizes.string(fromByteCount: $0) } ?? ""
        default:
            field.leadingAnchor.constraint(equalTo: cell.leadingAnchor).isActive = true
            field.stringValue = node.dateModified.map { dates.string(from: $0) } ?? ""
        }
        NSLayoutConstraint.activate([
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor),
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
        ])
        return cell
    }
}
