import AppKit
import ExplorerCore
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

// Print… (`file.print`, DEV-147): PDFs, images and plain text print in MacExplorer through the
// standard print panel; images get an accessory with the layouts Full page photo, 4 × 6 in,
// 5 × 7 in, Wallet and Contact sheet, the copies of each picture and "Fit picture to frame".
// Every other document is printed by its default app (``LiveDocumentPrinter``).

// MARK: - Routes

/// How a document is printed.
public nonisolated enum PrintRoute: String, Hashable, Sendable, CaseIterable {
    /// `PDFDocument.printOperation(for:scalingMode:autoRotate:)`.
    case pdf
    /// The picture layouts of ``ImagePrintView``.
    case image
    /// The text in an `NSTextView`.
    case text
    /// The print Apple Event (`aevt/pdoc`) to the default app.
    case application

    /// The route of a document by its type (from the name; the file is not read).
    public static func route(for url: URL) -> PrintRoute {
        guard let type = UTType(filenameExtension: url.pathExtension.lowercased()) else { return .application }
        if type.conforms(to: .pdf) { return .pdf }
        if type.conforms(to: .image), readableImageTypes.contains(type.identifier) { return .image }
        if type.conforms(to: .plainText) { return .text }
        return .application
    }

    /// The image types ImageIO decodes.
    static let readableImageTypes: Set<String> = Set((CGImageSourceCopyTypeIdentifiers() as? [String]) ?? [])
}

// MARK: - Picture layouts

/// The layouts of the picture accessory (Windows' photo printing layouts).
public nonisolated enum ImagePrintLayout: String, Hashable, Sendable, CaseIterable {
    case fullPage, fourBySix, fiveBySeven, wallet, contactSheet

    /// "Full page photo", "4 × 6 in." …
    public var title: String {
        switch self {
        case .fullPage: loc("print.layout.fullPage")
        case .fourBySix: loc("print.layout.fourBySix")
        case .fiveBySeven: loc("print.layout.fiveBySeven")
        case .wallet: loc("print.layout.wallet")
        case .contactSheet: loc("print.layout.contactSheet")
        }
    }

    /// The size of one print in points (72 pt = 1 in); `nil` for the layouts that divide the
    /// page.
    var printSize: CGSize? {
        switch self {
        case .fullPage, .contactSheet: nil
        case .fourBySix: CGSize(width: 288, height: 432)
        case .fiveBySeven: CGSize(width: 360, height: 504)
        case .wallet: CGSize(width: 180, height: 234)
        }
    }

    /// The gap between prints (⅛ in).
    static let gap: CGFloat = 9
    /// The grid of a contact sheet (35 pictures per page).
    static let contactSheetGrid = (columns: 5, rows: 7)

    /// The picture frames of one page in page coordinates (top-left origin), row by row.
    public func frames(in page: CGSize) -> [CGRect] {
        guard page.width > 0, page.height > 0 else { return [] }
        switch self {
        case .fullPage:
            return [CGRect(origin: .zero, size: page)]
        case .contactSheet:
            let grid = Self.contactSheetGrid
            let width = (page.width - Self.gap * CGFloat(grid.columns - 1)) / CGFloat(grid.columns)
            let height = (page.height - Self.gap * CGFloat(grid.rows - 1)) / CGFloat(grid.rows)
            return Self.grid(columns: grid.columns, rows: grid.rows, size: CGSize(width: width, height: height), in: page)
        case .fourBySix, .fiveBySeven, .wallet:
            guard let size = printSize else { return [] }
            let portrait = Self.fit(size, in: page)
            let landscape = Self.fit(CGSize(width: size.height, height: size.width), in: page)
            let best = landscape.columns * landscape.rows > portrait.columns * portrait.rows ? landscape : portrait
            guard best.columns > 0, best.rows > 0 else {
                // A print larger than the page: one frame scaled down to fit it.
                let scale = min(page.width / size.width, page.height / size.height)
                let fitted = CGSize(width: size.width * scale, height: size.height * scale)
                return [CGRect(x: (page.width - fitted.width) / 2, y: (page.height - fitted.height) / 2, width: fitted.width, height: fitted.height)]
            }
            return Self.grid(columns: best.columns, rows: best.rows, size: best.size, in: page)
        }
    }

    private static func fit(_ size: CGSize, in page: CGSize) -> (columns: Int, rows: Int, size: CGSize) {
        let columns = Int(((page.width + gap) / (size.width + gap)).rounded(.down))
        let rows = Int(((page.height + gap) / (size.height + gap)).rounded(.down))
        return (max(columns, 0), max(rows, 0), size)
    }

    /// A grid of equal frames centred on the page.
    private static func grid(columns: Int, rows: Int, size: CGSize, in page: CGSize) -> [CGRect] {
        let totalWidth = size.width * CGFloat(columns) + gap * CGFloat(columns - 1)
        let totalHeight = size.height * CGFloat(rows) + gap * CGFloat(rows - 1)
        let left = max((page.width - totalWidth) / 2, 0)
        let top = max((page.height - totalHeight) / 2, 0)
        var frames: [CGRect] = []
        for row in 0..<rows {
            for column in 0..<columns {
                frames.append(CGRect(x: left + CGFloat(column) * (size.width + gap), y: top + CGFloat(row) * (size.height + gap),
                                     width: size.width, height: size.height))
            }
        }
        return frames
    }
}

/// Where each picture goes: the layout, the copies of each picture and whether pictures fill
/// their frames (cropped, "Fit picture to frame") or are shown whole.
public nonisolated struct ImagePrintPlan: Hashable, Sendable {
    /// One picture on a page.
    public struct Placement: Hashable, Sendable {
        /// The index of the picture.
        public var imageIndex: Int
        /// The frame in page coordinates.
        public var frame: CGRect
    }

    /// The layout.
    public var layout: ImagePrintLayout
    /// The copies of each picture (1 … 99).
    public var copies: Int
    /// Whether pictures fill their frames (cropped) instead of fitting inside them.
    public var fitsToFrame: Bool

    /// A plan.
    public init(layout: ImagePrintLayout = .fullPage, copies: Int = 1, fitsToFrame: Bool = true) {
        self.layout = layout
        self.copies = min(max(copies, 1), Self.maximumCopies)
        self.fitsToFrame = fitsToFrame
    }

    /// The largest number of copies of each picture.
    public static let maximumCopies = 99

    /// The pages: the copies of each picture follow each other, page after page.
    public func pages(imageCount: Int, pageSize: CGSize) -> [[Placement]] {
        let frames = layout.frames(in: pageSize)
        guard imageCount > 0, !frames.isEmpty else { return [] }
        let slots = (0..<imageCount).flatMap { Array(repeating: $0, count: copies) }
        return stride(from: 0, to: slots.count, by: frames.count).map { start in
            zip(slots[start..<min(start + frames.count, slots.count)], frames).map { Placement(imageIndex: $0, frame: $1) }
        }
    }
}

// MARK: - The picture view

/// The paginated view of the pictures: one page per page of the plan.
final class ImagePrintView: NSView {
    /// The pictures in order.
    let images: [NSImage]
    /// The printable size of one page.
    let pageSize: CGSize
    /// The plan (the accessory changes it).
    var plan: ImagePrintPlan {
        didSet { layoutPages() }
    }

    /// The pages of the plan.
    private(set) var pages: [[ImagePrintPlan.Placement]] = []

    init(images: [NSImage], pageSize: CGSize, plan: ImagePrintPlan) {
        self.images = images
        self.pageSize = pageSize
        self.plan = plan
        super.init(frame: CGRect(origin: .zero, size: pageSize))
        layoutPages()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    nonisolated override var isFlipped: Bool { true }

    private func layoutPages() {
        pages = plan.pages(imageCount: images.count, pageSize: pageSize)
        setFrameSize(NSSize(width: pageSize.width, height: pageSize.height * CGFloat(max(pages.count, 1))))
        needsDisplay = true
    }

    override func knowsPageRange(_ range: NSRangePointer) -> Bool {
        range.pointee = NSRange(location: 1, length: max(pages.count, 1))
        return true
    }

    override func rectForPage(_ page: Int) -> NSRect {
        NSRect(x: 0, y: pageSize.height * CGFloat(page - 1), width: pageSize.width, height: pageSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        for (pageIndex, page) in pages.enumerated() {
            let top = pageSize.height * CGFloat(pageIndex)
            for placement in page where images.indices.contains(placement.imageIndex) {
                let frame = placement.frame.offsetBy(dx: 0, dy: top)
                guard frame.intersects(dirtyRect) else { continue }
                draw(images[placement.imageIndex], in: frame)
            }
        }
    }

    private func draw(_ image: NSImage, in frame: CGRect) {
        let size = image.size
        guard size.width > 0, size.height > 0 else { return }
        let scale = plan.fitsToFrame ? max(frame.width / size.width, frame.height / size.height)
            : min(frame.width / size.width, frame.height / size.height)
        let drawn = CGSize(width: size.width * scale, height: size.height * scale)
        let target = CGRect(x: frame.midX - drawn.width / 2, y: frame.midY - drawn.height / 2, width: drawn.width, height: drawn.height)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: frame).addClip()
        image.draw(in: target, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
        NSGraphicsContext.restoreGraphicsState()
    }
}

// MARK: - The accessory

/// The picture options of the print panel: Layout, Copies of each picture and Fit picture to
/// frame; changes update the panel's preview.
final class ImagePrintAccessoryController: NSViewController, NSPrintPanelAccessorizing {
    /// The index of the layout in ``ImagePrintLayout/allCases``.
    @objc dynamic var layoutIndex: Int = 0 {
        didSet { apply() }
    }
    /// The copies of each picture.
    @objc dynamic var copies: Int = 1 {
        didSet { apply() }
    }
    /// Whether pictures fill their frames.
    @objc dynamic var fitsToFrame: Bool = true {
        didSet { apply() }
    }

    private weak var printView: ImagePrintView?
    let layoutPopUp = NSPopUpButton(frame: .zero, pullsDown: false)
    let copiesField = NSTextField()
    let copiesStepper = NSStepper()
    let fitCheckbox = NSButton(checkboxWithTitle: "", target: nil, action: nil)

    init(printView: ImagePrintView) {
        self.printView = printView
        super.init(nibName: nil, bundle: nil)
        title = loc("print.pictures.title")
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    /// The layout titles in the pop-up's order.
    var layoutTitles: [String] { ImagePrintLayout.allCases.map(\.title) }

    /// The chosen layout.
    var layout: ImagePrintLayout {
        ImagePrintLayout.allCases.indices.contains(layoutIndex) ? ImagePrintLayout.allCases[layoutIndex] : .fullPage
    }

    override func loadView() {
        layoutPopUp.addItems(withTitles: layoutTitles)
        layoutPopUp.selectItem(at: layoutIndex)
        layoutPopUp.target = self
        layoutPopUp.action = #selector(layoutChanged(_:))
        layoutPopUp.setAccessibilityLabel(Self.withoutColon(loc("print.layout.label")))
        copiesStepper.minValue = 1
        copiesStepper.maxValue = Double(ImagePrintPlan.maximumCopies)
        copiesStepper.integerValue = copies
        copiesStepper.target = self
        copiesStepper.action = #selector(copiesStepped(_:))
        copiesStepper.setAccessibilityLabel(Self.withoutColon(loc("print.copies.label")))
        copiesField.integerValue = copies
        copiesField.formatter = NumberFormatter.copiesFormatter
        copiesField.target = self
        copiesField.action = #selector(copiesTyped(_:))
        copiesField.setAccessibilityLabel(Self.withoutColon(loc("print.copies.label")))
        copiesField.widthAnchor.constraint(equalToConstant: 48).isActive = true
        fitCheckbox.title = loc("print.fitToFrame")
        fitCheckbox.state = fitsToFrame ? .on : .off
        fitCheckbox.target = self
        fitCheckbox.action = #selector(fitToggled(_:))
        let copiesRow = NSStackView(views: [copiesField, copiesStepper])
        copiesRow.spacing = 4
        let grid = NSGridView(views: [
            [NSTextField(labelWithString: loc("print.layout.label")), layoutPopUp],
            [NSTextField(labelWithString: loc("print.copies.label")), copiesRow],
            [NSGridCell.emptyContentView, fitCheckbox],
        ])
        grid.column(at: 0).xPlacement = .trailing
        grid.rowAlignment = .firstBaseline
        grid.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView()
        container.addSubview(grid)
        NSLayoutConstraint.activate([
            grid.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 20),
            grid.trailingAnchor.constraint(lessThanOrEqualTo: container.trailingAnchor, constant: -20),
            grid.topAnchor.constraint(equalTo: container.topAnchor, constant: 12),
            grid.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -12),
        ])
        view = container
    }

    private static func withoutColon(_ label: String) -> String {
        label.hasSuffix(":") ? String(label.dropLast()) : label
    }

    @objc private func layoutChanged(_ sender: NSPopUpButton) { layoutIndex = sender.indexOfSelectedItem }

    @objc private func copiesStepped(_ sender: NSStepper) {
        copies = sender.integerValue
        copiesField.integerValue = copies
    }

    @objc private func copiesTyped(_ sender: NSTextField) {
        copies = min(max(sender.integerValue, 1), ImagePrintPlan.maximumCopies)
        copiesStepper.integerValue = copies
    }

    @objc private func fitToggled(_ sender: NSButton) { fitsToFrame = sender.state == .on }

    private func apply() {
        printView?.plan = ImagePrintPlan(layout: layout, copies: copies, fitsToFrame: fitsToFrame)
    }

    func localizedSummaryItems() -> [[NSPrintPanel.AccessorySummaryKey: String]] {
        [
            [.itemName: Self.withoutColon(loc("print.layout.label")), .itemDescription: layout.title],
            [.itemName: Self.withoutColon(loc("print.copies.label")), .itemDescription: String(copies)],
            [.itemName: loc("print.fitToFrame"), .itemDescription: fitsToFrame ? loc("print.value.on") : loc("print.value.off")],
        ]
    }

    func keyPathsForValuesAffectingPreview() -> Set<String> { ["layoutIndex", "copies", "fitsToFrame"] }
}

private extension NumberFormatter {
    /// Whole numbers 1 … 99.
    static var copiesFormatter: NumberFormatter {
        let formatter = NumberFormatter()
        formatter.numberStyle = .none
        formatter.minimum = 1
        formatter.maximum = NSNumber(value: ImagePrintPlan.maximumCopies)
        formatter.allowsFloats = false
        return formatter
    }
}

// MARK: - Operations

/// The contents of a document printed in MacExplorer, read off the main actor.
nonisolated enum PrintContents: Sendable {
    case pdf(Data)
    case image(Data)
    case text(String)
}

/// An in-process print job: the route and its operation.
struct PreparedPrintOperation {
    var route: PrintRoute
    var urls: [URL]
    var operation: NSPrintOperation
}

/// Builds and runs the in-process print operations.
enum InProcessPrinting {
    /// The queue that reads the documents (blocking file I/O stays off the cooperative pool).
    private nonisolated static let readQueue = DispatchQueue(label: "de.macexplorer.commands.print")

    /// Reads the documents of the in-process routes; unreadable ones are left out and reported
    /// by the caller.
    nonisolated static func read(_ urls: [URL]) async -> [URL: PrintContents] {
        await withCheckedContinuation { continuation in
            readQueue.async {
                var contents: [URL: PrintContents] = [:]
                for url in urls {
                    switch PrintRoute.route(for: url) {
                    case .pdf: if let data = try? Data(contentsOf: url) { contents[url] = .pdf(data) }
                    case .image: if let data = try? Data(contentsOf: url) { contents[url] = .image(data) }
                    case .text: if let text = readText(url) { contents[url] = .text(text) }
                    case .application: continue
                    }
                }
                continuation.resume(returning: contents)
            }
        }
    }

    /// The text of a file: UTF-8, else the encoding Foundation detects.
    private nonisolated static func readText(_ url: URL) -> String? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        if let text = String(data: data, encoding: .utf8) { return text }
        var encoding = String.Encoding.utf8
        return try? String(contentsOf: url, usedEncoding: &encoding)
    }

    /// The print settings: the user's paper with ¼-inch margins.
    static func printInfo() -> NSPrintInfo {
        let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        info.topMargin = 18
        info.bottomMargin = 18
        info.leftMargin = 18
        info.rightMargin = 18
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        return info
    }

    /// The printable size of a page of `info`.
    static func pageSize(of info: NSPrintInfo) -> CGSize {
        CGSize(width: info.paperSize.width - info.leftMargin - info.rightMargin, height: info.paperSize.height - info.topMargin - info.bottomMargin)
    }

    /// One operation per PDF and per text, one for all pictures, in the order of `urls`.
    static func operations(for urls: [URL], contents: [URL: PrintContents], printInfo: NSPrintInfo) -> [PreparedPrintOperation] {
        var prepared: [PreparedPrintOperation] = []
        var images: [(url: URL, image: NSImage)] = []
        for url in urls {
            switch contents[url] {
            case .pdf(let data)?:
                guard let document = PDFDocument(data: data),
                      let operation = document.printOperation(for: printInfo, scalingMode: .pageScaleToFit, autoRotate: true) else { continue }
                operation.jobTitle = FileNameCodec.displayName(of: url)
                prepared.append(PreparedPrintOperation(route: .pdf, urls: [url], operation: operation))
            case .image(let data)?:
                if let image = NSImage(data: data) { images.append((url, image)) }
            case .text(let text)?:
                prepared.append(PreparedPrintOperation(route: .text, urls: [url], operation: textOperation(text, title: FileNameCodec.displayName(of: url),
                                                                                                           printInfo: printInfo)))
            case nil:
                continue
            }
        }
        if !images.isEmpty {
            let view = ImagePrintView(images: images.map(\.image), pageSize: pageSize(of: printInfo), plan: ImagePrintPlan())
            let operation = NSPrintOperation(view: view, printInfo: printInfo)
            let panel = operation.printPanel
            panel.options.insert([.showsPreview, .showsCopies, .showsPaperSize, .showsOrientation])
            panel.addAccessoryController(ImagePrintAccessoryController(printView: view))
            operation.jobTitle = images.count == 1 ? FileNameCodec.displayName(of: images[0].url) : loc("print.pictures.title")
            prepared.append(PreparedPrintOperation(route: .image, urls: images.map(\.url), operation: operation))
        }
        return prepared
    }

    /// A text in the system font of the user's size, wrapped to the page width.
    static func textOperation(_ text: String, title: String, printInfo: NSPrintInfo) -> NSPrintOperation {
        let size = pageSize(of: printInfo)
        let view = NSTextView(frame: CGRect(origin: .zero, size: size))
        view.isEditable = false
        view.isRichText = false
        view.font = .monospacedSystemFont(ofSize: 10, weight: .regular)
        view.textContainer?.containerSize = CGSize(width: size.width, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = true
        view.isVerticallyResizable = true
        view.string = text
        view.sizeToFit()
        let operation = NSPrintOperation(view: view, printInfo: printInfo)
        operation.jobTitle = title
        return operation
    }

    /// Runs an operation with the print panel: as a sheet of the key window (awaited), else
    /// app-modal from the run loop.
    static func run(_ operation: NSPrintOperation) async {
        operation.showsPrintPanel = true
        operation.showsProgressPanel = true
        guard let window = NSApp?.keyWindow ?? NSApp?.mainWindow else {
            // App-modal from the run loop, not from a main-actor job (a modal session inside a
            // job would hold every other main-actor job until it ends).
            RunLoop.main.perform { MainActor.assumeIsolated { _ = operation.run() } }
            return
        }
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let completion = PrintCompletion(continuation)
            operation.runModal(for: window, delegate: completion, didRun: #selector(PrintCompletion.printOperationDidRun(_:success:contextInfo:)),
                               contextInfo: nil)
        }
    }
}

/// Resumes the caller when the print sheet ends (it keeps itself alive until then).
private final class PrintCompletion: NSObject {
    private var continuation: CheckedContinuation<Void, Never>?
    private var keepAlive: PrintCompletion?

    init(_ continuation: CheckedContinuation<Void, Never>) {
        self.continuation = continuation
        super.init()
        keepAlive = self
    }

    @objc func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        continuation?.resume()
        continuation = nil
        keepAlive = nil
    }
}
