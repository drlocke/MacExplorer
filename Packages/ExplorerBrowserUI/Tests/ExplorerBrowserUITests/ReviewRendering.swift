import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDesignTestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerPreview
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerBrowserUI

/// Renders every layout and page of the content area into PNG files for visual review (plan §9
/// snapshots: the pages the snapshot mode's fixture home cannot populate). Runs only when
/// `MX_RENDER_DIR` is set (`TEST_RUNNER_MX_RENDER_DIR=… xcodebuild test -only-testing:…`), never in
/// normal runs; it changes the process-wide appearance and language while it runs.
@MainActor
@Suite(.enabled(if: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] != nil), .serialized, .timeLimit(.minutes(20)))
struct ReviewRendering {
    static var directory: URL { URL(filePath: ProcessInfo.processInfo.environment["MX_RENDER_DIR"] ?? NSTemporaryDirectory()) }
    static let appearances: [(name: String, appearance: NSAppearance.Name)] = [("light", .aqua), ("dark", .darkAqua)]
    static let reference = Date(timeIntervalSinceReferenceDate: 812_000_000)

    /// Renders the browser view of `fixture` in both appearances.
    static func write(_ fixture: BrowserFixture, name: String, language: String) async throws {
        guard let controller = fixture.controller, let window = fixture.hostWindow else { return }
        for (suffix, appearanceName) in appearances {
            let appearance = NSAppearance(named: appearanceName)
            NSApp.appearance = appearance
            window.appearance = appearance
            await fixture.settle()
            // Icons load asynchronously.
            try? await Task.sleep(for: .milliseconds(250))
            await fixture.settle()
            markForDisplay(controller.view)
            controller.view.layoutSubtreeIfNeeded()
            controller.view.displayIfNeeded()
            guard let data = ViewSnapshot.pngData(of: controller.view) else { continue }
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: directory.appending(component: "browser-\(name)-\(suffix)-\(language).png"))
        }
        NSApp.appearance = nil
    }

    static func markForDisplay(_ view: NSView) {
        view.needsDisplay = true
        view.layer?.setNeedsDisplay()
        for subview in view.subviews { markForDisplay(subview) }
    }

    /// Runs `body` with the process-wide language (views refresh on later main-queue turns,
    /// outside task-locals).
    static func inLanguage(_ language: String, _ body: () async throws -> Void) async rethrows {
        let previous = LocalizationOverride.globalLanguage
        LocalizationOverride.globalLanguage = language
        defer { LocalizationOverride.globalLanguage = previous }
        try await LocalizationOverride.$language.withValue(language) { try await body() }
    }

    /// A fixture whose icons come from the system (type icons; the files do not exist).
    static func makeFixture(settings: [String: SettingValue] = [:]) async throws -> BrowserFixture {
        let fixture = try await BrowserFixture.make(settings: settings)
        fixture.environment.imageProvider = PreviewImageProvider(iconService: IconService(), thumbnailService: nil)
        return fixture
    }

    /// A folder with folders, files of several types, sizes and dates, a tagged file and one
    /// long name.
    static func populateDocuments(_ fixture: BrowserFixture) {
        let folder = fixture.home + "/Documents"
        for (index, name) in ["Archive", "Invoices", "Projects"].enumerated() {
            fixture.fileSystem.addFolder(folder + "/" + name, modified: reference.addingTimeInterval(Double(-index) * 3_600))
        }
        let files: [(String, Int64, String, [FinderTag])] = [
            ("Budget 2026.csv", 39_000, "Comma-separated values", []),
            ("Meeting notes.md", 5_400, "Markdown document", [FinderTag(name: "Red", color: .red), FinderTag(name: "Work", color: .blue)]),
            ("Project plan.txt", 2_300, "Plain text document", []),
            ("Quarterly report for the management board, final version (reviewed).pdf", 4_800_000, "PDF document", []),
            ("Readme.rtf", 19_000, "Rich text document", []),
            ("Screenshot 2026-09-25 at 10.02.png", 1_250_000, "PNG image", [FinderTag(name: "Green", color: .green)]),
        ]
        for (index, file) in files.enumerated() {
            fixture.fileSystem.addFile(folder + "/" + file.0, size: file.1, modified: reference.addingTimeInterval(Double(-index - 3) * 86_400),
                                       typeDescription: file.2, tags: file.3)
        }
    }

    @Test(arguments: ["en", "de"]) func folderLayouts(language: String) async throws {
        try await Self.inLanguage(language) {
            let fixture = try await Self.makeFixture()
            Self.populateDocuments(fixture)
            try await fixture.open("Documents", size: NSSize(width: 900, height: 560))
            fixture.tab.selection.setSelection([fixture.rowID("Meeting notes.md")], focus: fixture.rowID("Meeting notes.md"), cause: .click)
            for layout in ViewLayout.allCases {
                try await fixture.switchLayout(layout)
                try await Self.write(fixture, name: "folder-\(layout.rawValue)", language: language)
            }
            // Grouped by type, with check boxes.
            try await fixture.switchLayout(.details)
            try await fixture.set(true, for: AppSettings.Keys.viewItemCheckBoxes)
            fixture.tab.updateView { $0.groupBy = .type }
            await fixture.settle()
            try await Self.write(fixture, name: "folder-details-grouped", language: language)
            try await fixture.switchLayout(.tiles)
            try await Self.write(fixture, name: "folder-tiles-grouped", language: language)
        }
    }

    @Test(arguments: ["en", "de"]) func emptyFolderAndSearchResults(language: String) async throws {
        try await Self.inLanguage(language) {
            let fixture = try await Self.makeFixture()
            fixture.fileSystem.addFolder(fixture.home + "/Empty")
            try await fixture.open("Empty", size: NSSize(width: 900, height: 400))
            try await Self.write(fixture, name: "empty-folder", language: language)

            let results = try await Self.makeFixture()
            Self.populateDocuments(results)
            let request = SearchRequest(query: "report", scope: results.location("Documents"))
            let items = ["Quarterly report for the management board, final version (reviewed).pdf", "Readme.rtf"].compactMap {
                results.fileSystem.storedItem(results.home + "/Documents/" + $0)
            }
            results.serve(.search(request), items: items)
            try await results.open(location: .search(request), size: NSSize(width: 900, height: 400))
            try await Self.write(results, name: "search-results", language: language)

            let none = try await Self.makeFixture()
            let nothing = SearchRequest(query: "zebra", scope: none.location("Documents"))
            none.serve(.search(nothing), items: [])
            try await none.open(location: .search(nothing), size: NSSize(width: 900, height: 400))
            try await Self.write(none, name: "search-empty", language: language)
        }
    }

    @Test(arguments: ["en", "de"]) func thisMacAndTrash(language: String) async throws {
        try await Self.inLanguage(language) {
            let fixture = try await Self.makeFixture()
            let root = fixture.root
            var startup = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: root + "/Volumes/Macintosh HD", uuid: "BOOT", kind: .startup)
            startup.capacity = VolumeCapacity(total: 1_000_000_000_000, available: 400_000_000_000)
            var archive = FakeVolumeEvents.volume(name: "Archive", mountPoint: root + "/Volumes/Archive", uuid: "ARC")
            archive.capacity = VolumeCapacity(total: 500_000_000_000, available: 20_000_000_000)
            var usb = FakeVolumeEvents.volume(name: "USB Stick with a long volume name", mountPoint: root + "/Volumes/USB", uuid: "USB")
            usb.capacity = VolumeCapacity(total: 64_000_000_000, available: 50_000_000_000)
            fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [startup, archive, usb])))
            try await eventuallyOnMain("the volumes are listed") { fixture.app.volumes.volumes.count == 3 }
            try await fixture.open(location: .thisMac, size: NSSize(width: 900, height: 500))
            try await eventuallyOnMain("This Mac shows its groups") {
                fixture.tab.resolvedView.resolution != nil && (fixture.grid?.snapshot.items.count ?? 0) >= 9
            }
            await fixture.settleGrid()
            try await Self.write(fixture, name: "thismac", language: language)

            let trash = try await Self.makeFixture()
            let deleted = (0..<4).map { index in
                FileItem(url: URL(filePath: trash.root + "/Users/alex/.Trash/Old file \(index).txt"), kind: .file, typeDescription: "Plain text document",
                         size: Int64(1_000 * (index + 1)), dateModified: Self.reference,
                         extra: [.originalLocation: .string("/Users/alex/Documents"), .dateDeleted: .date(Self.reference.addingTimeInterval(Double(index) * 600))])
            }
            trash.serve(.trash, items: deleted)
            try await trash.open(location: .trash, size: NSSize(width: 900, height: 360))
            try await Self.write(trash, name: "trash", language: language)
        }
    }
    @Test(arguments: ["en", "de"]) func homeGalleryAndNetwork(language: String) async throws {
        try await Self.inLanguage(language) {
            let fixture = try await BrowserFixture.make { _, root in
                for folder in ["Desktop", "Documents", "Downloads", "Pictures", "Music", "Movies"] {
                    try? FileManager.default.createDirectory(atPath: root + "/Users/alex/" + folder, withIntermediateDirectories: true)
                }
            }
            fixture.environment.imageProvider = ReviewImageProvider(base: PreviewImageProvider(iconService: IconService(), thumbnailService: nil))
            var recents: [URL] = []
            for name in ["Budget 2026.csv", "Quarterly report for the management board, final version (reviewed).pdf", "Meeting notes.md"] {
                let path = fixture.home + "/Documents/" + name
                FileManager.default.createFile(atPath: path, contents: Data("x".utf8))
                fixture.fileSystem.addFile(path, modified: Self.reference)
                recents.append(URL(filePath: path))
            }
            fixture.fakes.recentFiles.set(recents.enumerated().map { .init(url: $1, lastUsed: fixture.fakes.scheduler.date.addingTimeInterval(Double(-$0) * 3_600)) })
            _ = await fixture.app.stores.favorites.add(recents[1])
            try await fixture.open(location: .home, size: NSSize(width: 900, height: 700))
            try await eventuallyOnMain("Home shows favorites and recent") {
                fixture.fakes.scheduler.advance(by: 0.2)
                let sections = fixture.homePage?.sections ?? []
                return sections.count >= 3 && sections.allSatisfy { $0.id == .quickAccess || !$0.entries.isEmpty }
            }
            await fixture.settle()
            try await Self.write(fixture, name: "home", language: language)

            let gallery = try await BrowserFixture.make()
            gallery.environment.imageProvider = ReviewImageProvider(base: PreviewImageProvider(iconService: IconService(), thumbnailService: nil))
            var pictures: [FileItem] = []
            for index in 0..<24 {
                let month = index < 10 ? 9 : 8
                let portrait = index % 3 == 0
                pictures.append(gallery.picture(String(format: "IMG_%04d.jpg", index), taken: BrowserFixture.date(2026, month, 1 + index % 10),
                                                width: portrait ? 3_000 : 4_000, height: portrait ? 4_000 : 3_000))
            }
            gallery.serve(.gallery, items: pictures)
            try await gallery.open(location: .gallery, size: NSSize(width: 900, height: 600))
            try await eventuallyOnMain("the gallery shows the items") { gallery.gallery?.items.count == pictures.count }
            gallery.tab.selection.setSelection([pictures[2].id], focus: pictures[2].id, cause: .click)
            try await Self.write(gallery, name: "gallery", language: language)

            let network = try await Self.makeFixture()
            let hosts = ["mini", "NAS-Office", "Living Room Apple TV", "printer-2nd-floor"].map { name in
                VirtualItems.item(id: VirtualItems.id("host", name), target: .location(.networkHost(NetworkHost(name: name))), name: name,
                                  symbolName: name.contains("NAS") ? "externaldrive.connected.to.line.below" : "desktopcomputer",
                                  typeDescription: "Computer")
            }
            network.serve(.network, items: hosts)
            try await network.open(location: .network, size: NSSize(width: 900, height: 420))
            try await Self.write(network, name: "network", language: language)
        }
    }
}

/// Type icons from the system and coloured gradient thumbnails for pictures (the review files
/// do not exist).
nonisolated final class ReviewImageProvider: ItemImageProviding {
    private let base: any ItemImageProviding

    init(base: any ItemImageProviding) {
        self.base = base
    }

    func placeholderIcon(for request: IconRequest) -> IconImage? { base.placeholderIcon(for: request) }
    func icon(for request: IconRequest) async -> IconImage? { await base.icon(for: request) }
    func cachedThumbnail(for request: ThumbnailRequest) -> ThumbnailImage? { image(for: request) }
    func thumbnail(for request: ThumbnailRequest) async -> ThumbnailOutcome {
        image(for: request).map { .thumbnail($0) } ?? .unavailable(.noThumbnail)
    }
    func badge(_ badge: IconBadge, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) -> IconImage? {
        base.badge(badge, pointSize: pointSize, scale: scale, appearance: appearance)
    }
    func defaultApplicationIcon(for type: UTType, pointSize: CGFloat, scale: CGFloat, appearance: IconAppearance) async -> IconImage? {
        await base.defaultApplicationIcon(for: type, pointSize: pointSize, scale: scale, appearance: appearance)
    }

    private func image(for request: ThumbnailRequest) -> ThumbnailImage? {
        guard ["jpg", "png"].contains(request.url.pathExtension.lowercased()) else { return nil }
        let hue = CGFloat(abs(request.url.lastPathComponent.hashValue % 360)) / 360
        let width = 160, height = 120
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let top = NSColor(hue: hue, saturation: 0.5, brightness: 0.9, alpha: 1).cgColor
        let bottom = NSColor(hue: hue, saturation: 0.8, brightness: 0.45, alpha: 1).cgColor
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top, bottom] as CFArray, locations: [0, 1]) else { return nil }
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: CGFloat(height)), end: .zero, options: [])
        return context.makeImage().map { ThumbnailImage(cgImage: $0, scale: 1, source: .quickLook) }
    }
}
