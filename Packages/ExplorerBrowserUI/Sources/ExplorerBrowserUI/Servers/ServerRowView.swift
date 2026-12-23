import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// A row of a server overview (SRV-004): the symbol of the system, name and address, whether the
/// server answers, and one button per way in with the default one tinted.
@MainActor
final class ServerRowView: NSTableCellView {
    /// What the row shows.
    struct Content: Equatable {
        var server: ServerEntry
        var status: ServerStatus
        /// The width the buttons of all rows need, so they stand below each other.
        var buttonsWidth: CGFloat
        var typography: Typography
        var palette: Theme.Palette
    }

    private(set) var content: Content?
    /// Connects over a way.
    var onConnect: ((ServerWay) -> Void)?
    /// Shows the ways that have no room, below a button.
    var onMore: ((ServerWay.ID?, NSView) -> Void)?

    private let symbolView = NSImageView()
    let nameLabel = NSTextField(labelWithString: "")
    let addressLabel = NSTextField(labelWithString: "")
    private let statusView = NSImageView()
    let statusLabel = NSTextField(labelWithString: "")
    let detailLabel = NSTextField(labelWithString: "")
    private(set) var wayButtons: [ServerWayButton] = []
    let moreButton = NSButton(title: "", target: nil, action: nil)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        textField = nameLabel
        for label in [nameLabel, addressLabel, statusLabel, detailLabel] {
            label.lineBreakMode = .byTruncatingTail
            label.cell?.truncatesLastVisibleLine = true
            // The row speaks its text as one sentence.
            label.setAccessibilityElement(false)
            addSubview(label)
        }
        for view in [symbolView, statusView] {
            view.imageScaling = .scaleNone
            view.setAccessibilityElement(false)
            addSubview(view)
        }
        moreButton.bezelStyle = .push
        moreButton.image = NSImage(systemSymbolName: "ellipsis", accessibilityDescription: nil)
        moreButton.imagePosition = .imageOnly
        moreButton.target = self
        moreButton.action = #selector(showMore)
        moreButton.setAccessibilityLabel(loc("servers.page.moreWays"))
        moreButton.toolTip = loc("servers.page.moreWays")
        addSubview(moreButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    nonisolated override var isFlipped: Bool { true }

    override var backgroundStyle: NSView.BackgroundStyle { didSet { applyColors() } }

    func show(_ content: Content) {
        let old = self.content
        guard old != content else { return }
        self.content = content
        let server = content.server
        let typography = content.typography
        symbolView.image = SymbolCatalog.image(server.system.symbolName, pointSize: 20 * CGFloat(typography.scale))
        nameLabel.font = typography.font(.headline)
        nameLabel.stringValue = server.name
        for label in [addressLabel, detailLabel] { label.font = typography.font(.secondary) }
        statusLabel.font = typography.font(.body)
        addressLabel.stringValue = server.address
        let detail = content.status.detail(of: server)
        statusView.image = SymbolCatalog.image(content.status.reachability(of: server).symbolName, pointSize: typography.pointSize(.body))
        statusLabel.stringValue = content.status.title(of: server)
        detailLabel.stringValue = detail ?? ""
        let spokenStatus = [statusLabel.stringValue, detail].compactMap { $0 }.joined(separator: ", ")
        for view in [statusView, statusLabel, detailLabel] as [NSView] { view.toolTip = spokenStatus }
        nameLabel.toolTip = server.name
        addressLabel.toolTip = server.address
        setAccessibilityLabel(server.name == server.address ? server.name : [server.name, server.address].joined(separator: ", "))
        setAccessibilityValue(spokenStatus)
        if old?.server != server || old?.typography != typography { rebuildButtons(server, typography: typography) }
        for button in wayButtons {
            let text = content.status.text(of: button.way, in: server)
            button.toolTip = text ?? button.way.kind.detailedTitle
            button.setAccessibilityHelp(text)
        }
        applyColors()
        needsLayout = true
    }

    private func rebuildButtons(_ server: ServerEntry, typography: Typography) {
        wayButtons.forEach { $0.removeFromSuperview() }
        wayButtons = server.usableWays.enumerated().map { index, way in
            let button = ServerWayButton(way: way, title: server.title(of: way), isDefault: index == 0, typography: typography)
            button.target = self
            button.action = #selector(connect(_:))
            button.setAccessibilityLabel(loc("servers.page.connect \(server.name) \(server.title(of: way))"))
            addSubview(button)
            return button
        }
        moreButton.font = typography.font(.body)
    }

    private func applyColors() {
        guard let content else { return }
        let isEmphasized = backgroundStyle == .emphasized
        let secondary = isEmphasized ? NSColor.alternateSelectedControlTextColor : content.palette.secondaryText
        nameLabel.textColor = isEmphasized ? .alternateSelectedControlTextColor : .labelColor
        statusLabel.textColor = nameLabel.textColor
        addressLabel.textColor = secondary
        detailLabel.textColor = secondary
        symbolView.contentTintColor = secondary
        statusView.contentTintColor = isEmphasized ? secondary : Theme.reachability(content.status.reachability(of: content.server))
    }

    @objc private func connect(_ sender: ServerWayButton) { onConnect?(sender.way) }

    @objc private func showMore() { onMore?(nil, moreButton) }

    // MARK: Layout

    /// The buttons that have room; the menu of the last button offers the others.
    static func visibleButtons(widths: [CGFloat], available: CGFloat, gap: CGFloat, more: CGFloat) -> Int {
        let total = widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1))
        if total <= available { return widths.count }
        var used = more
        var count = 0
        for width in widths {
            guard used + width + gap <= available else { break }
            used += width + gap
            count += 1
        }
        return count
    }

    /// The width the buttons of a server need.
    static func buttonsWidth(of server: ServerEntry, typography: Typography) -> CGFloat {
        let ways = server.usableWays
        let widths = ways.enumerated().map { ServerWayButton(way: $1, title: server.title(of: $1), isDefault: $0 == 0, typography: typography).fittingWidth }
        return widths.reduce(0, +) + gap * CGFloat(max(0, widths.count - 1))
    }

    static let gap: CGFloat = 6

    override func layout() {
        super.layout()
        guard let content else { return }
        let scale = CGFloat(content.typography.scale)
        let height = bounds.height
        let padding: CGFloat = 8
        let symbolWidth = 32 * scale
        let nameMinimum = 130 * scale
        // Narrow windows keep the symbol of the status; its text is in the tooltip and is spoken.
        let showsStatusText = bounds.width >= 620 * scale
        let statusWidth = showsStatusText ? min(260 * scale, max(170 * scale, bounds.width * 0.26)) : 22 * scale
        let room = max(0, bounds.width - 2 * padding - symbolWidth - nameMinimum - statusWidth - 2 * 12)
        let area = min(content.buttonsWidth, room)
        let widths = wayButtons.map(\.fittingWidth)
        let moreWidth = ceil(moreButton.intrinsicContentSize.width)
        let count = Self.visibleButtons(widths: widths, available: area, gap: Self.gap, more: moreWidth)
        var x = bounds.width - padding - area
        let buttonsX = x
        for (index, button) in wayButtons.enumerated() {
            button.isHidden = index >= count
            guard index < count else { continue }
            let size = NSSize(width: widths[index], height: ceil(button.intrinsicContentSize.height))
            button.frame = mirrored(NSRect(x: x, y: ((height - size.height) / 2).rounded(), width: size.width, height: size.height))
            x += size.width + Self.gap
        }
        moreButton.isHidden = count == wayButtons.count
        let moreHeight = ceil(moreButton.intrinsicContentSize.height)
        moreButton.frame = mirrored(NSRect(x: x, y: ((height - moreHeight) / 2).rounded(), width: moreWidth, height: moreHeight))

        symbolView.frame = mirrored(NSRect(x: padding, y: 0, width: symbolWidth - 4, height: height))
        let statusX = buttonsX - 12 - statusWidth
        let textX = padding + symbolWidth + 4
        placeLines(nameLabel, addressLabel, x: textX, width: max(0, statusX - 12 - textX))
        let glyph = 20 * scale
        statusLabel.isHidden = !showsStatusText
        detailLabel.isHidden = !showsStatusText || detailLabel.stringValue.isEmpty
        let lines = placeLines(statusLabel, detailLabel, x: statusX + glyph, width: max(0, statusWidth - glyph))
        statusView.frame = mirrored(showsStatusText ? NSRect(x: statusX, y: lines.minY, width: glyph - 2, height: lines.height)
            : NSRect(x: statusX, y: 0, width: glyph, height: height))
    }

    /// Puts one or two lines in the middle of the row and returns the frame of the first one.
    @discardableResult
    private func placeLines(_ first: NSTextField, _ second: NSTextField, x: CGFloat, width: CGFloat) -> NSRect {
        let firstHeight = ceil(first.intrinsicContentSize.height)
        let secondHeight = second.stringValue.isEmpty ? 0 : ceil(second.intrinsicContentSize.height)
        let top = ((bounds.height - firstHeight - secondHeight) / 2).rounded()
        let frame = NSRect(x: x, y: top, width: width, height: firstHeight)
        first.frame = mirrored(frame)
        second.frame = mirrored(NSRect(x: x, y: top + firstHeight, width: width, height: secondHeight))
        return frame
    }

    private func mirrored(_ rect: NSRect) -> NSRect {
        guard userInterfaceLayoutDirection == .rightToLeft else { return rect }
        return NSRect(x: bounds.width - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// Double clicks on a button belong to the button.
    func isButton(at point: NSPoint) -> Bool { (wayButtons + [moreButton]).contains { !$0.isHidden && $0.frame.contains(point) } }
}

/// The button of one way into a server.
@MainActor
final class ServerWayButton: NSButton {
    let way: ServerWay

    init(way: ServerWay, title: String, isDefault: Bool, typography: Typography) {
        self.way = way
        super.init(frame: .zero)
        self.title = title
        bezelStyle = .push
        font = typography.font(.body)
        image = SymbolCatalog.image(way.kind.symbolName, pointSize: typography.pointSize(.secondary))
        imagePosition = .imageLeading
        imageHugsTitle = true
        // The way a click on the server uses.
        tintProminence = isDefault ? .secondary : .none
        lineBreakMode = .byTruncatingTail
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    var fittingWidth: CGFloat { min(220, ceil(intrinsicContentSize.width)) }
}

/// The heading of a group in the overview of all servers.
@MainActor
final class ServerGroupRowView: NSTableCellView {
    let titleLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        textField = titleLabel
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setAccessibilityRole(.staticText)
        addSubview(titleLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    func show(title: String, typography: Typography, palette: Theme.Palette) {
        titleLabel.stringValue = title
        titleLabel.font = .systemFont(ofSize: typography.pointSize(.secondary), weight: .semibold)
        titleLabel.textColor = palette.secondaryText
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let height = ceil(titleLabel.intrinsicContentSize.height)
        titleLabel.frame = NSRect(x: 8, y: 4, width: max(0, bounds.width - 16), height: height)
    }
}
