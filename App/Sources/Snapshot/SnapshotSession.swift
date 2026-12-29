#if !DISTRIBUTION
import AppKit
import AVFoundation
import ExplorerChromeUI
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUI
import ExplorerFileSystem
import ExplorerModel
import ExplorerPreview
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// The neutral home folder of the snapshot mode: a user folder named "alex" with the standard
/// folders, a few sample documents, pictures for the Gallery (four months), a tagged file, a
/// favourite and recent items for Home, so snapshots never show the user's own files or names
/// and every page renders populated.
enum SnapshotFixture {
    /// The sample pictures of Pictures (name → colours of the gradient, months before the
    /// reference date).
    static let pictures: [(name: String, colors: (NSColor, NSColor), monthsBack: Int)] = [
        ("Beach.png", (.systemTeal, .systemYellow), 0), ("Mountains.png", (.systemIndigo, .systemGray), 0),
        ("City at night.png", (.systemPurple, .systemOrange), 1), ("Forest.png", (.systemGreen, .systemBrown), 2),
        ("Lake.png", (.systemBlue, .systemMint), 3),
    ]
    /// The tagged sample files of Documents and their tags (the sidebar's Tags, All Tags, tag
    /// views).
    static let taggedFiles: [(path: String, tag: FinderTag)] = [
        ("Budget 2026.csv", FinderTag(name: "Finance", color: .green)), ("Project plan.txt", FinderTag(name: "Work", color: .blue)),
        ("Meeting notes.md", FinderTag(name: "Work", color: .blue)),
    ]
    /// The tags of the fixture, each once, in the order of the files.
    static var tags: [FinderTag] {
        var seen = Set<String>()
        return taggedFiles.map(\.tag).filter { seen.insert($0.name).inserted }
    }
    /// The favourite sample file (Home ▸ Favorites).
    static let favoriteFile = "Project plan.txt"
    /// The recently opened sample files (Home ▸ Recent).
    static let recentFiles = ["Meeting notes.md", "Readme.rtf"]
    /// The sample files of Documents (name → contents).
    static let documents: [String: String] = [
        "Budget 2026.csv": "Month;Amount\nJanuary;1200\nFebruary;980\n",
        "Meeting notes.md": "# Meeting notes\n\n- Review the plan\n- Ship the release\n",
        "Project plan.txt": "Milestones and owners.\n",
        "Readme.rtf": "{\\rtf1\\ansi Readme}",
        "Archive/Old report.txt": "Last year's report.\n",
        "Invoices/Invoice 1001.txt": "Invoice 1001\n",
        "Invoices/Invoice 1002.txt": "Invoice 1002\n",
        "Projects/Website/index.html": "<html><body>Hello</body></html>\n",
    ]

    /// Creates the fixture below `root` and returns the home folder.
    static func make(in root: URL) throws -> URL {
        let manager = FileManager.default
        let home = root.appending(components: "Users", "alex", directoryHint: .isDirectory)
        for name in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies", "Public"] {
            try manager.createDirectory(at: home.appending(component: name, directoryHint: .isDirectory), withIntermediateDirectories: true) // posix-name: standard folder names of the fixture
        }
        // The `.localized` markers of a real home and of /Users: the standard folders show their
        // localized names ("Dokumente", "Benutzer") like on the user's Mac.
        for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies", "Public"].map({ home.appending(component: $0, directoryHint: .isDirectory) }) // posix-name: standard folder names of the fixture
            + [home.deletingLastPathComponent()] {
            try Data().write(to: folder.appending(component: ".localized"))
        }
        let documents = home.appending(component: "Documents", directoryHint: .isDirectory)
        let reference = Date(timeIntervalSinceReferenceDate: 812_000_000)
        for (index, (path, contents)) in Self.documents.sorted(by: { $0.key < $1.key }).enumerated() {
            let url = documents.appending(path: path)
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
            let date = reference.addingTimeInterval(TimeInterval(-index * 86_400))
            try manager.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: url.path)
        }
        let downloads = home.appending(component: "Downloads", directoryHint: .isDirectory)
        let notes = downloads.appending(component: "Notes.txt")
        try Data("Installer notes\n".utf8).write(to: notes)
        try manager.setAttributes([.modificationDate: reference, .creationDate: reference], ofItemAtPath: notes.path)
        // A PDF for the preview pane's document states (A11Y-G135); the movie follows in
        // ``writeMovie(in:)``. The documentation's screenshots show Downloads only with the files
        // of ``addDownloads(to:)``.
        let manual = downloads.appending(component: manualName) // posix-name: fixture file name
        try writePDF(to: manual, text: "MacExplorer Manual")
        try manager.setAttributes([.modificationDate: reference, .creationDate: reference], ofItemAtPath: manual.path)
        // A file without a preview ("No preview available") and an alias of the notes (the
        // Properties window's Alias tab) for the display-settings matrix (A11Y-G135).
        let data = downloads.appending(component: noPreviewName) // posix-name: fixture file name
        try Data((0..<4_096).map { UInt8(truncatingIfNeeded: $0 &* 31) }).write(to: data)
        try manager.setAttributes([.modificationDate: reference, .creationDate: reference], ofItemAtPath: data.path)
        let alias = downloads.appending(component: aliasName) // posix-name: fixture file name
        try URL.writeBookmarkData(try notes.bookmarkData(options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: nil), to: alias)
        try manager.setAttributes([.modificationDate: reference, .creationDate: reference], ofItemAtPath: alias.path)
        let pictures = home.appending(component: "Pictures", directoryHint: .isDirectory)
        for (index, picture) in Self.pictures.enumerated() {
            let url = pictures.appending(component: picture.name) // posix-name: fixture file names
            try writePicture(to: url, colors: picture.colors)
            let date = Calendar(identifier: .gregorian).date(byAdding: .month, value: -picture.monthsBack, to: reference)?
                .addingTimeInterval(TimeInterval(-index * 3_600)) ?? reference
            try manager.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: url.path)
        }
        for (path, tag) in Self.taggedFiles {
            let tagged = documents.appending(path: path)
            let attribute = FinderTag.userTagsAttribute(for: [tag])
            _ = attribute.withUnsafeBytes { bytes in
                setxattr(tagged.path, FinderTag.userTagsAttributeName, bytes.baseAddress, bytes.count, 0, 0)
            }
        }
        // Folders get the reference date last (creating their children changed it), so every
        // snapshot shows the same dates.
        let subpaths = try manager.subpathsOfDirectory(atPath: home.path).map { home.path + "/" + $0 }
        let folders = subpaths.filter { path in
            var isDirectory: ObjCBool = false
            return manager.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue
        } + [home.path]
        for folder in folders.sorted(by: { $0.count > $1.count }) {
            try manager.setAttributes([.modificationDate: reference, .creationDate: reference], ofItemAtPath: folder)
        }
        // A hidden folder nobody may read: `--snapshot-location ~/.Locked` shows the access-denied
        // page (A11Y-G135). ``unlock(in:)`` opens it again before the next fixture is made.
        let locked = home.appending(component: lockedFolderName, directoryHint: .isDirectory) // posix-name: fixture folder name
        try manager.createDirectory(at: locked, withIntermediateDirectories: true)
        try manager.setAttributes([.modificationDate: reference, .creationDate: reference, .posixPermissions: 0], ofItemAtPath: locked.path)
        return home
    }

    /// The PDF of Downloads.
    nonisolated static let manualName = "Manual.pdf"
    /// The file of Downloads that no preview renderer shows.
    nonisolated static let noPreviewName = "Data.bin"
    /// The alias of Downloads ▸ Notes.txt.
    nonisolated static let aliasName = "Notes alias"
    /// The movie of Downloads.
    nonisolated static let movieName = "Clip.mov"
    /// The unreadable hidden folder of the home folder.
    nonisolated static let lockedFolderName = ".Locked"

    /// Makes the unreadable folder of an earlier fixture below `root` removable again.
    static func unlock(in root: URL) {
        unlock(home: root.appending(components: "Users", "alex", directoryHint: .isDirectory))
    }

    /// Makes the unreadable folder of a fixture home removable.
    static func unlock(home: URL) {
        let locked = home.appending(component: lockedFolderName, directoryHint: .isDirectory) // posix-name: fixture folder name
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path)
    }

    /// Writes a one-page PDF with a line of text.
    static func writePDF(to url: URL, text: String) throws {
        var box = CGRect(x: 0, y: 0, width: 420, height: 297)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else { throw CocoaError(.fileWriteUnknown) }
        context.beginPDFPage(nil)
        let graphics = NSGraphicsContext(cgContext: context, flipped: false)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        (text as NSString).draw(at: NSPoint(x: 40, y: 140), withAttributes: [.font: NSFont.systemFont(ofSize: 28, weight: .semibold)]) // lint:allow sample PDF generated for snapshot renders
        NSGraphicsContext.restoreGraphicsState()
        context.endPDFPage()
        context.closePDF()
    }

    /// Writes the fixture's movie into Downloads: two seconds of a gradient, H.264 (the preview
    /// pane's video state, A11Y-G135).
    static func writeMovie(in home: URL) async throws {
        let url = home.appending(components: "Downloads", movieName) // posix-name: fixture file name
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let width = 320, height = 180
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
        ])
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: .zero)
        for frame in 0..<4 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(10)) }
            guard let pool = adaptor.pixelBufferPool else { throw CocoaError(.fileWriteUnknown) }
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            guard let buffer else { throw CocoaError(.fileWriteUnknown) }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let base = CVPixelBufferGetBaseAddress(buffer), let space = CGColorSpace(name: CGColorSpace.sRGB),
               let context = CGContext(data: base, width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) {
                let shade = CGFloat(frame) / 4
                context.setFillColor(CGColor(red: 0.1 + shade * 0.2, green: 0.4, blue: 0.8 - shade * 0.2, alpha: 1)) // lint:allow sample movie frame generated for snapshot renders
                context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 2))
        }
        input.markAsFinished()
        await writer.finishWriting()
        if writer.status != .completed { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        let reference = Date(timeIntervalSinceReferenceDate: 812_000_000)
        try FileManager.default.setAttributes([.modificationDate: reference, .creationDate: reference], ofItemAtPath: url.path)
        let downloads = url.deletingLastPathComponent()
        try FileManager.default.setAttributes([.modificationDate: reference, .creationDate: reference], ofItemAtPath: downloads.path)
    }

    /// Writes a 640 × 427 PNG with a diagonal gradient.
    static func writePicture(to url: URL, colors: (NSColor, NSColor)) throws {
        let width = 640, height = 427
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { throw CocoaError(.fileWriteUnknown) }
        let start = colors.0.usingColorSpace(.sRGB)?.cgColor ?? colors.0.cgColor
        let end = colors.1.usingColorSpace(.sRGB)?.cgColor ?? colors.1.cgColor
        if let gradient = CGGradient(colorsSpace: space, colors: [start, end] as CFArray, locations: [0, 1]) {
            context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        }
        context.setFillColor(CGColor(gray: 1, alpha: 0.35)) // lint:allow sample picture generated for snapshot renders
        context.fillEllipse(in: CGRect(x: width / 2 - 60, y: height / 2 - 60, width: 120, height: 120))
        guard let image = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    }

    /// Seeds the stores of an environment on the fixture: the favourite file and the recent files
    /// and folder of Home, and the fixture's tags in the tag registry (what the first launch's
    /// merge of the tags in use adds; the snapshot mode never asks Spotlight).
    static func seed(_ environment: AppEnvironment, home: URL) async {
        let stores = environment.app.stores
        for tag in tags {
            _ = stores.tags.add(tag.name, color: tag.color)
        }
        let documents = home.appending(component: "Documents", directoryHint: .isDirectory)
        _ = await stores.favorites.add(documents.appending(component: favoriteFile)) // posix-name: fixture file name
        for name in recentFiles {
            _ = await stores.recentItems.recordFileOpened(documents.appending(component: name)) // posix-name: fixture file names
        }
        _ = await stores.recentItems.recordFolderVisit(documents.appending(component: "Projects", directoryHint: .isDirectory), origin: .user)
    }
}

/// The texts of a snapshot window, written as `<stem>.json` next to `<stem>.png`.
nonisolated struct SnapshotTexts: Codable, Hashable, Sendable {
    /// The window title.
    var windowTitle: String
    /// The active tab's title.
    var tabTitle: String
    /// The breadcrumb's segment titles, root first.
    var breadcrumb: [String]
    /// The address bar's edit text.
    var editText: String
    /// The language the window was rendered in.
    var language: String?
    /// The soft descriptor limit of the process (OPS-G018: raised at launch, or forced with
    /// `-MXTestForceNOFILE`).
    var descriptorLimit: Int?
    /// Process start to the first frame of the window with its folder listed (VIEWS-G222; the
    /// snapshot mode's launch without the time spent creating and seeding the fixture).
    var launchMilliseconds: Double?
    /// The localization review of the window (MAC-G088, PANE-165).
    var review: SnapshotReview?
    /// The spare window's footprint (`--snapshot-measure-spare`, VIEWS-G220).
    var spareFootprint: SnapshotSpareMeasurement.Result?

    /// The texts of a window.
    @MainActor
    init(window: NSWindow, tab: TabModel, app: AppModel, language: String?) {
        windowTitle = window.title
        tabTitle = tab.titleInfo.baseTitle
        breadcrumb = BreadcrumbModel(location: tab.location, context: app.breadcrumbContext).segments.map(\.title)
        editText = app.editText(for: tab.location)
        self.language = language
        descriptorLimit = DescriptorLimit.current().map { Int(clamping: $0.soft) }
    }

    /// Writes the texts as JSON (failures are logged; the picture is the snapshot's result).
    func write(to url: URL) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try encoder.encode(self).write(to: url, options: .atomic)
        } catch {
            Log.app.error("Writing the snapshot texts failed: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }
}

/// `--snapshot <dir>`: opens one window on the fixture home, waits until its tab is loaded,
/// renders the window into `<dir>/<stem>.png` (and its texts into `<stem>.json`) and quits
/// (plan §9 snapshots, `make snapshots`).
final class SnapshotSession {
    /// The window's content size.
    static let windowSize = NSSize(width: 1180, height: 740)
    /// The longest wait for the tab to load.
    static let loadTimeout: Duration = .seconds(10)

    private let request: LaunchArguments.SnapshotRequest
    private let arguments: LaunchArguments
    private(set) var environment: AppEnvironment?

    /// A session for a request.
    init(request: LaunchArguments.SnapshotRequest, arguments: LaunchArguments) {
        self.request = request
        self.arguments = arguments
    }

    /// The fixture's folder of this process: one per process, so snapshot processes that run at
    /// the same time (parallel test runs) never replace each other's fixture.
    static let root = FileManager.default.temporaryDirectory
        .appending(components: "MacExplorer", "Snapshot", "\(ProcessInfo.processInfo.processIdentifier)", directoryHint: .isDirectory) // posix-name: process identifier

    /// Removes this process's fixture (when the snapshot is written).
    static func removeFixture() {
        SnapshotFixture.unlock(in: root)
        try? FileManager.default.removeItem(at: root)
    }

    /// Renders the snapshot; returns the written file, `nil` on failure.
    func run() async -> URL? {
        do {
            let root = Self.root
            // The fixture's own work is not part of a launch (VIEWS-G222's measurement leaves it out).
            let fixtureStart = ContinuousClock.now
            SnapshotFixture.unlock(in: root)
            try? FileManager.default.removeItem(at: root)
            let home = try SnapshotFixture.make(in: root)
            do {
                try await SnapshotFixture.writeMovie(in: home)
            } catch {
                Log.app.error("Snapshot: the fixture movie could not be written: \(ExplorerError.logDescription(of: error), privacy: .public)")
            }
            var fixtureTime = ContinuousClock.now - fixtureStart
            if let appearance = request.appearance {
                NSApp.appearance = NSAppearance(named: appearance == .dark ? .darkAqua : .aqua)
            }
            var configuration = AppConfiguration.snapshot(root: root, home: home, arguments: arguments)
            // MAC-G088: the reviewed dialogs are presented on a recording host (never on screen).
            if let makeDialogs = SnapshotDialogs.makeDialogs(for: request.dialog) { configuration.makeDialogs = makeDialogs }
            let environment = await AppEnvironment.make(configuration)
            self.environment = environment
            let seedStart = ContinuousClock.now
            await SnapshotFixture.seed(environment, home: home)
            fixtureTime += ContinuousClock.now - seedStart
            let location = Self.location(for: request.location, home: home)
            // Home names the parent folder of each pin: "/Users" on a Mac, but the temporary folder
            // for the fixture's home folder, which no picture may show.
            if location == .home { environment.app.stores.quickAccess.unpin(home) }
            let window = await environment.app.openWindow(at: location)
            guard let assembly = environment.windowFactory.assembly(for: window.id), let nsWindow = assembly.window, let tab = window.activeTab else {
                return nil
            }
            nsWindow.setContentSize(NSSize(width: request.width.map { CGFloat($0) } ?? Self.windowSize.width, height: Self.windowSize.height))
            if let scale = request.scale {
                guard Self.center(nsWindow, onDisplayWithScale: scale) else { return nil }
            } else {
                nsWindow.center()
            }
            await Self.waitUntilLoaded(tab)
            // `--snapshot-tabs`: more tabs at the location, the first stays active.
            for _ in 1..<max(request.tabCount, 1) { window.openTab(at: location, activate: false) }
            nsWindow.displayIfNeeded()
            let fixtureMilliseconds = Double(fixtureTime.components.seconds) * 1000 + Double(fixtureTime.components.attoseconds) / 1e15
            let launchMilliseconds = LaunchInstrumentation.processStartDate().map { Date().timeIntervalSince($0) * 1000 - fixtureMilliseconds }
            if let layout = request.layout {
                // The folder's view resolves after the first listing and would replace a layout
                // set earlier (template layouts of This Mac and Libraries), so it comes last.
                await Self.waitUntilViewResolved(tab)
                tab.updateView { $0.layout = layout }
                await tab.contents.waitForArrangement()
            }
            if let name = request.selection {
                await Self.select(name, in: tab)
            }
            if let pane = request.pane {
                await Self.show(pane, in: window, controller: assembly.controller, environment: environment)
            }
            if let state = request.state {
                if state == .commandFinder {
                    await Self.showCommandFinder(typing: request.text ?? "new", controller: assembly.controller, environment: environment)
                } else {
                    await Self.enter(state, tab: tab, window: window, controller: assembly.controller, environment: environment)
                }
            }
            try? await Task.sleep(for: .milliseconds(600))
            await Self.waitForThumbnails(environment.thumbnailService)
            nsWindow.displayIfNeeded()
            // The stem names the language the window was rendered in (forced, else the one macOS chose).
            let language = arguments.language ?? Bundle.main.preferredLocalizations.first
            let stem = request.fileStem(language: language)
            let file = request.outputDirectory.appending(component: stem + ".png") // posix-name: sanitized file stem
            guard WindowSnapshot.write(nsWindow, to: file, webPictures: await WindowSnapshot.webPictures(in: nsWindow)) else { return nil }
            // The reviewed dialogs are rendered as `<stem>-<window>.png` (A11Y-G135).
            let outputDirectory = request.outputDirectory
            SnapshotDialogs.picture = { name, window in
                let picture = outputDirectory.appending(component: stem + "-" + LaunchArguments.SnapshotRequest.sanitized(name) + ".png") // posix-name: sanitized file stem
                if !WindowSnapshot.write(window, to: picture) { Log.app.error("Snapshot: the picture of \(name, privacy: .public) could not be written") }
            }
            // The texts of the window next to the picture (reviews of the localized names and
            // texts without reading the picture; NAV-003, MAC-G088).
            var texts = SnapshotTexts(window: nsWindow, tab: tab, app: environment.app, language: language)
            texts.launchMilliseconds = launchMilliseconds
            var review = SnapshotReview(window: nsWindow, controller: assembly.controller)
            if let state = request.state {
                review.dialogs.merge(await Self.reviewStateWindows(state, besides: nsWindow, environment: environment)) { _, new in new }
            }
            if let dialog = request.dialog {
                review.dialogs.merge(await SnapshotDialogs.review(dialog, tab: tab, window: window, home: home, environment: environment)) { _, new in new }
            }
            texts.review = review
            if request.measuresSpare {
                texts.spareFootprint = await SnapshotSpareMeasurement.measure(environment)
            }
            texts.write(to: file.deletingPathExtension().appendingPathExtension("json"))
            Log.app.notice("Snapshot written")
            return file
        } catch {
            Log.app.error("The snapshot fixture could not be created: \(error.localizedDescription, privacy: .public)")
            return nil
        }
    }

    /// Centers the window on a display with at least `scale` pixels per point (`--snapshot-scale`;
    /// `NSWindow.center()` always takes the main display). `false` when no such display is connected.
    private static func center(_ window: NSWindow, onDisplayWithScale scale: Double) -> Bool {
        guard let screen = NSScreen.screens.first(where: { $0.backingScaleFactor >= scale }) else {
            Log.app.error("Snapshot: no display with \(scale) pixels per point is connected")
            return false
        }
        window.setFrameOrigin(NSPoint(x: screen.visibleFrame.midX - window.frame.width / 2, y: screen.visibleFrame.midY - window.frame.height / 2))
        return true
    }

    /// Opens Properties of the tab's selected item (else "Meeting notes.md" of Documents) and
    /// reviews each of its tabs (MAC-G088, PANE-165); the window closes afterwards.
    static func reviewProperties(of tab: TabModel, home: URL, environment: AppEnvironment) async -> [String: SnapshotReview.DialogReview] {
        let item = tab.selection.selectedItems.first?.url
            ?? home.appending(components: "Documents", "Meeting notes.md")
        return await reviewProperties(of: item, environment: environment)
    }

    /// Opens Properties of `item` and reviews each of its tabs; the window closes afterwards.
    static func reviewProperties(of item: URL, environment: AppEnvironment) async -> [String: SnapshotReview.DialogReview] {
        guard let coordinator = environment.app.dialogs as? DialogCoordinator else { return [:] }
        let before = coordinator.properties.controllers.count
        coordinator.showProperties(PropertiesRequest(items: [item], tab: .general))
        let deadline = ContinuousClock.now.advanced(by: loadTimeout)
        while coordinator.properties.controllers.count <= before || coordinator.properties.controllers.last?.tabIDs.isEmpty != false,
              ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let controller = coordinator.properties.controllers.last, let window = controller.window else {
            Log.app.error("Snapshot: the Properties window did not open")
            return [:]
        }
        // The facts load asynchronously (sizes, versions, sharing).
        try? await Task.sleep(for: .milliseconds(800))
        var reviews: [String: SnapshotReview.DialogReview] = [:]
        for id in controller.tabIDs {
            _ = controller.select(id)
            window.contentView?.layoutSubtreeIfNeeded()
            try? await Task.sleep(for: .milliseconds(300))
            window.displayIfNeeded()
            SnapshotDialogs.picture?("properties.\(id.rawValue)", window)
            reviews["properties.\(id.rawValue)"] = SnapshotReview.DialogReview(window: window)
        }
        controller.cancel()
        return reviews
    }

    /// Puts the window into a transient state of `--snapshot-state` (bounded waits).
    static func enter(_ state: LaunchArguments.SnapshotState, tab: TabModel, window: WindowModel, controller: ExplorerWindowController,
                      environment: AppEnvironment) async {
        environment.app.keyWindowID = window.id
        controller.window?.makeKeyAndOrderFront(nil)
        let deadline = ContinuousClock.now.advanced(by: loadTimeout)
        switch state {
        case .addressEdit:
            while !controller.navigationBar.addressBar.isEditing, ContinuousClock.now < deadline {
                controller.focusAddressBar(editing: true, text: nil)
                try? await Task.sleep(for: .milliseconds(100))
            }
            if !controller.navigationBar.addressBar.isEditing { Log.app.error("Snapshot: the address bar did not start editing") }
        case .detailsGrouped:
            await waitUntilViewResolved(tab)
            tab.updateView { $0.layout = .details; $0.groupBy = .type }
            await tab.contents.waitForArrangement()
        case .detailsDescending:
            await waitUntilViewResolved(tab)
            tab.updateView { $0.layout = .details; $0.groupBy = nil; $0.sort = [ExplorerCore.SortDescriptor(key: .name, ascending: false)] }
            await tab.contents.waitForArrangement()
        case .homeCollapsed:
            var expanded = environment.app.settings[AppSettings.Keys.uiHomeExpandedSections]
            expanded[AppSettings.HomeSectionID.recent.rawValue] = false
            _ = environment.app.stores.settings.set(expanded, for: AppSettings.Keys.uiHomeExpandedSections)
            while environment.app.settings[AppSettings.Keys.uiHomeExpandedSections][AppSettings.HomeSectionID.recent.rawValue] != false,
                  ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
        case .renameInvalid:
            await beginInvalidRename(tab: tab, controller: controller, environment: environment, until: deadline)
        case .twoFolders:
            await showSecondFolder(in: window)
        case .workspaces:
            await showWorkspaces(in: window, environment: environment)
        case .diskSpace:
            await showDiskSpace(.folders, tab: tab, until: deadline)
        case .largestFiles:
            await showDiskSpace(.largestFiles, tab: tab, until: deadline)
        case .duplicates:
            await showDiskSpace(.duplicates, tab: tab, until: deadline)
        case .comparison, .comparisonText:
            await showComparison(in: window, innerPath: state == .comparisonText ? "Texts/Offer.md" : "")
        case .commandFinder:
            await showCommandFinder(typing: "new", controller: controller, environment: environment)
        case .automaticRules:
            await prepareRules(environment: environment)
        case .servers:
            await showServers(in: window, environment: environment)
        }
    }

    /// Adds the sample servers, shows their overview with the answers of the checks, and opens one
    /// server in the navigation pane.
    private static func showServers(in window: WindowModel, environment: AppEnvironment) async {
        guard let tab = window.activeTab else { return }
        let servers = environment.app.servers
        servers.update(.importServers) { $0 = SnapshotFixture.servers() }
        _ = await tab.navigate(to: .servers(group: nil))
        for server in servers.list.servers { _ = await servers.finishedStatus(of: server) }
        let tree = window.navigationTree
        tree.serversChanged()
        if let nas = servers.list.servers.first(where: { $0.address == "nas.local" }) {
            if let node = tree.nodeID(of: .server(nas.id)) { tree.expand(node) }
            tab.selection.select(ServerItems.item(for: nas).id)
        }
        try? await Task.sleep(for: .milliseconds(800))
    }

    /// Opens Find Command or Folder… with a text; the picture includes the panel.
    private static func showCommandFinder(typing text: String, controller: ExplorerWindowController, environment: AppEnvironment) async {
        environment.app.keyWindowID = controller.windowModel.id
        controller.window?.makeKeyAndOrderFront(nil)
        controller.toggleCommandFinder(text: text)
        // Pins, recent folders and the items of the menus arrive a moment after the panel.
        try? await Task.sleep(for: .seconds(1))
        if controller.window?.childWindows?.contains(where: \.canBecomeKey) != true { Log.app.error("Snapshot: Find Command or Folder… did not open") }
    }

    /// Analyses the tab's folder and shows a list of the finished analysis.
    private static func showDiskSpace(_ mode: StorageView.Mode, tab: TabModel, until deadline: ContinuousClock.Instant) async {
        guard let folder = tab.folderURL else { return }
        do {
            try SnapshotFixture.addLargeFiles(to: tab.app.homeDirectory)
        } catch {
            Log.app.error("Snapshot: the large files could not be created: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
        await tab.analyzeDiskSpace(of: folder)
        await tab.showStorageList(mode)
        let storage = tab.app.storage
        func isRunning() -> Bool { mode == .duplicates ? storage.duplicates(in: folder).isRunning : storage.analysis(of: folder).isRunning }
        while isRunning() || tab.contents.isArranging || tab.contents.snapshot.isEmpty, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        // The chart and the list follow the finished analysis.
        try? await Task.sleep(for: .milliseconds(800))
    }

    /// Opens the Invoices folder beside the tab's folder (Downloads) and selects a new invoice.
    private static func showSecondFolder(in window: WindowModel) async {
        guard let tab = window.activeTab else { return }
        do {
            let invoices = try SnapshotFixture.addDownloads(to: tab.app.homeDirectory)
            guard let side = window.openSplit(at: .folder(invoices)) else { return }
            await waitUntilLoaded(side)
            await select(SnapshotFixture.newInvoiceName, in: tab)
        } catch {
            Log.app.error("Snapshot: the downloads could not be created: \(ExplorerError.logDescription(of: error), privacy: .public)")
        }
    }

    /// Creates two versions of a project beside the tab's folder and compares them in the tab.
    private static func showComparison(in window: WindowModel, innerPath: String) async {
        guard let tab = window.activeTab, let folder = tab.folderURL else { return }
        let roots: [URL]
        do {
            roots = try SnapshotFixture.makeComparedFolders(in: folder)
        } catch {
            Log.app.error("Snapshot: the compared folders could not be created: \(ExplorerError.logDescription(of: error), privacy: .public)")
            return
        }
        _ = await tab.navigate(to: .comparison(ComparisonRequest(left: roots[0], right: roots[1], innerPath: innerPath)))
        guard let comparison = tab.comparison else { return }
        comparison.activate()
        await comparison.waitUntilComplete()
        if innerPath.isEmpty { comparison.select(["Schedule.txt"]) } else { comparison.step(forward: true) }
        try? await Task.sleep(for: .milliseconds(500))
    }

    /// Saves three workspaces with the names of the documentation and leaves the first one open.
    private static func showWorkspaces(in window: WindowModel, environment: AppEnvironment) async {
        await showSecondFolder(in: window)
        window.openTab(at: .thisMac, activate: false)
        let store = environment.app.stores.workspaces
        for (name, symbol) in [("Taxes 2026", "percent"), ("3D Printing", "cube"), ("Website", "globe")] { // lint:allow sample names a user types, not texts of the app
            store.save(window.captureWorkspace(name: name, symbolName: symbol))
        }
        environment.app.setNavigationSection(.workspaces, expanded: true)
        if let first = store.workspaces.first { window.openWorkspace(first) }
        for side in window.activeStripTab?.sides ?? [] { await waitUntilLoaded(side) }
        window.navigationTree.workspacesChanged()
    }

    /// Renames the selected item (else the first file) inline and types a colon after its
    /// first character, which the name field refuses with its balloon (bounded waits).
    private static func beginInvalidRename(tab: TabModel, controller: ExplorerWindowController, environment: AppEnvironment,
                                           until deadline: ContinuousClock.Instant) async {
        if tab.selection.selectedIDs.isEmpty, let file = tab.contents.snapshot.items.first(where: { !$0.isFolderLike }) {
            tab.selection.setSelection([file.id], focus: file.id, anchor: file.id)
        }
        tab.browserView?.focusItemList()
        // The folder's late row updates first: one that re-inserts the row would end the editor.
        try? await Task.sleep(for: .seconds(1))
        _ = await environment.menuTarget.perform(.fileRename)?.value
        var editor: FileNameFieldEditor?
        while editor == nil, ContinuousClock.now < deadline {
            if tab.rename.isEditing, let field = controller.window?.firstResponder as? FileNameFieldEditor {
                editor = field
            } else {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
        guard let editor else {
            Log.app.error("Snapshot: the inline rename did not start")
            return
        }
        editor.setSelectedRange(NSRange(location: min(1, editor.string.utf16.count), length: 0))
        editor.insertText(":", replacementRange: editor.selectedRange()) // lint:allow the character a user types, not a text of the app
        try? await Task.sleep(for: .milliseconds(300))
    }

    /// Puts sample files into Downloads of the fixture home, adds sample rules and runs one of
    /// them, so that the activity list has lines (RULE-001, RULE-007). The rules themselves
    /// never start in a snapshot (RULE-010).
    private static func prepareRules(environment: AppEnvironment) async {
        let home = environment.app.homeDirectory
        let downloads = home.appending(component: "Downloads", directoryHint: .isDirectory) // posix-name: standard folder name of the fixture
        let names = ["Vase.3mf", "Bracket.stl", "Phone Stand.3mf", "Invoice 1001.pdf", "Invoice 1002.pdf", "Manual.pdf"]
        for name in names {
            let url = downloads.appending(component: name) // posix-name: fixture file names
            try? Data(name.utf8).write(to: url)
            try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceReferenceDate: 812_000_000)], ofItemAtPath: url.path)
        }
        let rules = environment.app.rules
        let folders = RuleTemplate.Folders(homeDirectory: home.path(percentEncoded: false), cloud: environment.app.cloudRoots.first?.path)
        let models = rules.add(RuleTemplate.tidyModels.makeRule(folders: folders))
        let invoices = rules.add(FileRule(
            name: "Invoices", folderPath: folders.downloads, // lint:allow a sample name a user types, not a text of the app
            conditions: RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .pdf), RuleCondition(.name, .contains, text: "Invoice")]),
            actions: [RuleAction(.move, folderPath: folders.documents + "/Invoices"), RuleAction(.addTags, tags: [FinderTag(name: "Invoice", color: .green)])]
        ))
        rules.add(RuleTemplate.archiveOldDownloads.makeRule(folders: folders))
        rules.add(RuleTemplate.screenshotsByMonth.makeRule(folders: folders))
        await rules.runNow(invoices)
        for id in [models, invoices] { rules.turnOn(id, includingExistingItems: false) }
        await rules.waitUntilIdle()
    }

    /// Renders the Automatic Rules window with the editor, the templates and the activity list.
    private static func reviewRules(environment: AppEnvironment) async -> [String: SnapshotReview.DialogReview] {
        guard let coordinator = environment.app.dialogs as? DialogCoordinator else { return [:] }
        let controller = coordinator.makeRulesWindow()
        var reviews: [String: SnapshotReview.DialogReview] = [:]
        controller.model.select(environment.app.rules.rules.first.map { .rule($0.id) } ?? .gallery)
        await controller.model.waitForPreview()
        reviews["rules.editor"] = await SnapshotDialogs.review(controller.window, as: "rules.editor")
        controller.model.startNewRule()
        reviews["rules.gallery"] = await SnapshotDialogs.review(controller.window, as: "rules.gallery")
        controller.model.select(.activity)
        reviews["rules.activity"] = await SnapshotDialogs.review(controller.window, as: "rules.activity")
        controller.window.setContentSize(RulesWindowController.minimumSize)
        controller.model.select(environment.app.rules.rules.last.map { .rule($0.id) } ?? .gallery)
        await controller.model.waitForPreview()
        reviews["rules.narrow"] = await SnapshotDialogs.review(controller.window, as: "rules.narrow")
        return reviews
    }

    /// The windows a transient state opens besides the browser window, rendered and reviewed
    /// (the rename balloon of ``LaunchArguments/SnapshotState/renameInvalid``, the window of
    /// ``LaunchArguments/SnapshotState/automaticRules``).
    static func reviewStateWindows(_ state: LaunchArguments.SnapshotState, besides window: NSWindow,
                                   environment: AppEnvironment) async -> [String: SnapshotReview.DialogReview] {
        if state == .automaticRules { return await reviewRules(environment: environment) }
        guard state == .renameInvalid else { return [:] }
        let deadline = ContinuousClock.now.advanced(by: loadTimeout)
        var balloon: NSWindow?
        while balloon == nil, ContinuousClock.now < deadline {
            balloon = NSApp.windows.first { $0 !== window && $0.isVisible && String(describing: type(of: $0)).contains("Popover") }
            if balloon == nil { try? await Task.sleep(for: .milliseconds(50)) }
        }
        guard let balloon else {
            Log.app.error("Snapshot: the rename balloon did not appear")
            return [:]
        }
        return ["renameBalloon": await SnapshotDialogs.review(balloon, as: "renameBalloon")]
    }

    /// The location of `--snapshot-location`: a virtual location name, `search:<text>` (a
    /// search of Documents), an absolute or `~` path, or a path relative to the fixture home
    /// ("Documents").
    static func location(for text: String?, home: URL) -> Location {
        guard let text, !text.isEmpty else { return .appFolder(home.appending(component: "Documents", directoryHint: .isDirectory)) }
        if let named = LaunchArguments.SnapshotRequest.locationNames[text.lowercased()] { return named }
        if text.lowercased().hasPrefix(LaunchArguments.SnapshotRequest.searchPrefix) {
            let query = String(text.dropFirst(LaunchArguments.SnapshotRequest.searchPrefix.count))
            return .search(SearchRequest(query: query, scope: .appFolder(home.appending(component: "Documents", directoryHint: .isDirectory))))
        }
        if text.hasPrefix("/") { return .appFolder(URL(fileURLWithPath: text, isDirectory: true)) }
        if text.hasPrefix("~") {
            let rest = text.dropFirst().drop { $0 == "/" }
            return .appFolder(rest.isEmpty ? home : home.appending(path: String(rest), directoryHint: .isDirectory))
        }
        return .appFolder(home.appending(path: text, directoryHint: .isDirectory))
    }

    /// Selects the item named `name` in the tab's folder once it is listed (bounded).
    static func select(_ name: String, in tab: TabModel) async {
        let deadline = ContinuousClock.now.advanced(by: loadTimeout)
        while ContinuousClock.now < deadline {
            if let item = tab.contents.snapshot.items.first(where: { $0.name == name }) {
                tab.selection.setSelection([item.id], focus: item.id, anchor: item.id)
                return
            }
            try? await Task.sleep(for: .milliseconds(50))
        }
        Log.app.error("Snapshot: no item named \(name, privacy: .public) to select")
    }

    /// Shows the details or preview pane through its View command (the window is the key window
    /// of the model, so the command acts on it) and waits until the pane shows (bounded).
    static func show(_ pane: LaunchArguments.SnapshotPane, in window: WindowModel, controller: ExplorerWindowController, environment: AppEnvironment) async {
        environment.app.keyWindowID = window.id
        let rightPane = controller.panes.rightPane
        func isShown() -> Bool {
            switch pane {
            case .details: rightPane.mode.showsDetails
            case .preview: rightPane.mode.showsPreview
            }
        }
        if !isShown() {
            _ = await environment.menuTarget.perform(pane == .details ? .viewDetailsPane : .viewPreviewPane)?.value
        }
        let deadline = ContinuousClock.now.advanced(by: loadTimeout)
        while !isShown(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        if !isShown() { Log.app.error("Snapshot: the \(pane.rawValue, privacy: .public) pane did not appear") }
        // The details pane loads the selected item's properties asynchronously (bounded wait).
        let hasSelection = window.activeTab.map { !$0.selection.selectedIDs.isEmpty } ?? false
        if pane == .details, hasSelection, let model = rightPane.details?.model {
            while model.content.mode != .single, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    /// Waits until no thumbnail is outstanding (bounded): on a busy Mac they take longer than the
    /// window, and the picture would show the generic icons.
    static func waitForThumbnails(_ service: ThumbnailService) async {
        guard await service.pendingJobCount > 0 else { return }
        let deadline = ContinuousClock.now.advanced(by: .seconds(30))
        while await service.pendingJobCount > 0, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        // The cells fade the last thumbnail in.
        try? await Task.sleep(for: .milliseconds(400))
    }

    /// Waits until the tab's view settings are resolved for its location (bounded).
    static func waitUntilViewResolved(_ tab: TabModel) async {
        let deadline = ContinuousClock.now.advanced(by: loadTimeout)
        while tab.resolvedView.resolution == nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    /// Waits until the tab's first listing arrived and its arrangement is applied.
    static func waitUntilLoaded(_ tab: TabModel) async {
        let deadline = ContinuousClock.now.advanced(by: loadTimeout)
        while tab.directory == nil, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let directory = tab.directory else { return }
        _ = await directory.firstResponse()
        await tab.contents.waitForArrangement()
    }
}
#endif
