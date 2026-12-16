import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation
import UniformTypeIdentifiers

/// The facts of an item shown in error, delete and conflict dialogs (OPS-065: "the item with
/// icon or thumbnail, name, type, size and date modified").
public nonisolated struct ItemSummary: Hashable, Sendable {
    /// The item.
    public var url: URL
    /// The display name.
    public var name: String
    /// The kind ("PNG image" / „PNG-Bild“), when known.
    public var typeDescription: String?
    /// The logical size of a file (folders have none).
    public var size: Int64?
    /// The modification date.
    public var dateModified: Date?
    /// Whether the item is a folder.
    public var isFolder: Bool
    /// The content type (the type icon while the real icon loads).
    public var contentType: UTType?

    /// A summary from a URL alone (before the details arrive).
    public init(url: URL, name: String? = nil, isFolder: Bool? = nil) {
        self.url = url
        self.name = name ?? FileNameCodec.displayName(of: url)
        self.isFolder = isFolder ?? url.hasDirectoryPath
        contentType = self.isFolder ? .folder : UTType(filenameExtension: url.pathExtension)
    }

    /// A summary of a listed item.
    public init(item: FileItem) {
        url = item.url
        name = item.displayName
        typeDescription = item.typeDescription.isEmpty ? nil : item.typeDescription
        size = item.kind == .folder ? nil : item.size
        dateModified = item.dateModified
        isFolder = item.kind == .folder || item.kind == .volume
        contentType = item.contentType
    }

    /// The detail lines: "Type: …", "Size: …", "Date modified: …" (lines without a value are left out).
    public func detailLines(formatter: DialogFormatter) -> [String] {
        var lines: [String] = []
        if let typeDescription { lines.append(loc("item.type \(typeDescription)")) }
        if let size { lines.append(loc("item.size \(formatter.size(size))")) }
        if let dateModified { lines.append(loc("item.dateModified \(formatter.date(dateModified))")) }
        return lines
    }

    /// One line for VoiceOver and tooltips: "report.docx, Word document, 14 kilobytes, modified …".
    public func spokenDescription(formatter: DialogFormatter) -> String {
        var parts = [name]
        if let typeDescription { parts.append(typeDescription) }
        if let size { parts.append(formatter.spokenSize(size)) }
        if let dateModified { parts.append(loc("accessibility.item.modified \(formatter.spokenDate(dateModified))")) }
        return parts.joined(separator: ", ")
    }
}

/// Loads item summaries and icons off the main actor (never blocks the dialog).
@MainActor
public enum ItemSummaryLoader {
    /// The summary of `url` with type, size and date from the details service.
    public static func summary(of url: URL, environment: DialogEnvironment) async -> ItemSummary {
        guard let details = environment.itemDetails else { return ItemSummary(url: url) }
        do {
            let item = try await details.item(at: url, details: [])
            return ItemSummary(item: item)
        } catch {
            return ItemSummary(url: url)
        }
    }

    /// The icon of an item at `pointSize`: the provider's icon, else the type icon.
    public static func icon(for summary: ItemSummary, pointSize: CGFloat, appearance: NSAppearance, environment: DialogEnvironment) async -> NSImage {
        if let provider = environment.imageProvider {
            let kind: ItemKind = summary.isFolder ? .folder : .file
            let request = IconRequest(url: summary.url, contentType: summary.contentType, kind: kind, pointSize: pointSize,
                                      scale: 2, appearance: IconAppearance(appearance), modificationDate: summary.dateModified)
            if let image = await provider.icon(for: request) ?? provider.placeholderIcon(for: request) {
                return image.makeNSImage()
            }
        }
        return typeIcon(for: summary, pointSize: pointSize)
    }

    /// The generic icon of the item's type (no file access).
    public static func typeIcon(for summary: ItemSummary, pointSize: CGFloat) -> NSImage {
        let image = NSWorkspace.shared.icon(for: summary.contentType ?? (summary.isFolder ? .folder : .data))
        image.size = NSSize(width: pointSize, height: pointSize)
        return image
    }
}

/// An item's icon, name and detail lines (the "Interrupted Action" item block, OPS-065, and the
/// delete confirmation of one file, OPS-076). The details load asynchronously.
public final class ItemSummaryView: NSView {
    /// The icon.
    public let iconView = NSImageView()
    /// The bold name.
    public let nameLabel = NSTextField(labelWithString: "")
    /// Type, size and date lines.
    public let detailsLabel = NSTextField(wrappingLabelWithString: "")
    /// The summary shown.
    public private(set) var summary: ItemSummary
    /// The heading above the block ("Merge this folder:"), if any.
    public let headingLabel = NSTextField(labelWithString: "")
    private let environment: DialogEnvironment
    private var loadTask: Task<Void, Never>?
    private let iconSize: CGFloat

    /// A view for `summary`; `loadsDetails` fetches type, size, date and the real icon.
    public init(summary: ItemSummary, heading: String? = nil, environment: DialogEnvironment, iconSize: CGFloat = DialogMetrics.itemIconSize,
                loadsDetails: Bool = true, width: CGFloat = 320) {
        self.summary = summary
        self.environment = environment
        self.iconSize = iconSize
        super.init(frame: NSRect(x: 0, y: 0, width: width, height: iconSize))
        translatesAutoresizingMaskIntoConstraints = false
        iconView.image = ItemSummaryLoader.typeIcon(for: summary, pointSize: iconSize)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.hideFromAccessibility()
        nameLabel.font = .boldSystemFont(ofSize: NSFont.systemFontSize)
        nameLabel.lineBreakMode = .byTruncatingMiddle
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        detailsLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        detailsLabel.textColor = .secondaryLabelColor
        let text = NSStackView(views: [nameLabel, detailsLabel])
        text.orientation = .vertical
        text.alignment = .leading
        text.spacing = 2
        let row = NSStackView(views: [iconView, text])
        row.orientation = .horizontal
        row.alignment = .top
        row.spacing = DialogMetrics.spacing
        let column = NSStackView()
        column.orientation = .vertical
        column.alignment = .leading
        column.spacing = 4
        if let heading {
            headingLabel.stringValue = heading
            headingLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
            column.addArrangedSubview(headingLabel)
        }
        column.addArrangedSubview(row)
        column.translatesAutoresizingMaskIntoConstraints = false
        addSubview(column)
        NSLayoutConstraint.activate([
            iconView.widthAnchor.constraint(equalToConstant: iconSize),
            iconView.heightAnchor.constraint(equalToConstant: iconSize),
            column.leadingAnchor.constraint(equalTo: leadingAnchor),
            column.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            column.topAnchor.constraint(equalTo: topAnchor),
            column.bottomAnchor.constraint(equalTo: bottomAnchor),
            widthAnchor.constraint(equalToConstant: width),
            detailsLabel.widthAnchor.constraint(lessThanOrEqualToConstant: width - iconSize - DialogMetrics.spacing),
        ])
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        show(summary)
        if loadsDetails { load() }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    isolated deinit {
        loadTask?.cancel()
    }

    /// Shows a summary.
    public func show(_ summary: ItemSummary) {
        self.summary = summary
        nameLabel.stringValue = summary.name
        nameLabel.toolTip = summary.url.path(percentEncoded: false)
        let formatter = environment.formatter
        detailsLabel.stringValue = summary.detailLines(formatter: formatter).joined(separator: "\n")
        detailsLabel.isHidden = detailsLabel.stringValue.isEmpty
        setAccessibleName(summary.spokenDescription(formatter: formatter))
    }

    /// Loads details and the icon.
    public func load() {
        loadTask?.cancel()
        let url = summary.url
        let environment = environment
        let iconSize = iconSize
        let appearance = effectiveAppearance
        loadTask = Task { [weak self] in
            var loaded = await ItemSummaryLoader.summary(of: url, environment: environment)
            guard !Task.isCancelled, let self else { return }
            if loaded.name.isEmpty { loaded.name = self.summary.name }
            self.show(loaded)
            let image = await ItemSummaryLoader.icon(for: loaded, pointSize: iconSize, appearance: appearance, environment: environment)
            guard !Task.isCancelled else { return }
            self.iconView.image = image
        }
    }

    /// The load in flight (tests await it).
    public var pendingLoad: Task<Void, Never>? { loadTask }
}
