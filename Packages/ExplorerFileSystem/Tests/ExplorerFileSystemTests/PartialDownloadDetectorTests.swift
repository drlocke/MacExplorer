import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerFileSystem

/// PartialDownloadDetector: in-flight download containers without published progress (MAC-G052).
@Suite(.timeLimit(.minutes(3)))
struct PartialDownloadDetectorTests {
    @Test func containerKindsFromNameAndType() {
        #expect(PartialDownloadDetector.kind(name: "Movie.mp4.download", isDirectory: true) == .safariBundle)
        #expect(PartialDownloadDetector.kind(name: "Movie.mp4.download", isDirectory: false) == .generic)
        #expect(PartialDownloadDetector.kind(name: "setup.dmg.crdownload", isDirectory: false) == .chromium)
        #expect(PartialDownloadDetector.kind(name: "SETUP.DMG.CRDOWNLOAD", isDirectory: false) == .chromium)
        #expect(PartialDownloadDetector.kind(name: "paper.pdf.part", isDirectory: false) == .firefox)
        #expect(PartialDownloadDetector.kind(name: "archive.partial", isDirectory: false) == .generic)
        // Folders with the file extensions and names without a base name are not downloads.
        #expect(PartialDownloadDetector.kind(name: "Parts.part", isDirectory: true) == nil)
        #expect(PartialDownloadDetector.kind(name: ".download", isDirectory: false) == nil)
        #expect(PartialDownloadDetector.kind(name: "report.pdf", isDirectory: false) == nil)
        #expect(PartialDownloadDetector.partialDownloadExtensions == ["download", "crdownload", "part", "partial"])
        #expect(PartialDownloadDetector.badgeSymbolName == "arrow.down.circle.dotted")
    }

    @Test func listedContainersAreRecognized() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFile("Movie.mp4.download/Movie.mp4", size: 100)
        try directory.createFile("Movie.mp4.download/Info.plist", data: try TestFiles.plist([
            "DownloadEntryProgressBytesSoFar": 12_582_912, "DownloadEntryProgressTotalToLoad": 83_886_080,
            "DownloadEntryURL": "https://example.com/Movie.mp4",
        ]))
        try directory.createFile("setup.dmg.crdownload", size: 10)
        try directory.createFile("paper.pdf.part", size: 10)
        try directory.createFile("notes.txt")
        let items = try await DirectoryLister().items(in: directory.url)
        func kind(_ name: String) -> PartialDownloadDetector.Kind? {
            items.first { $0.name == name }.flatMap(PartialDownloadDetector.kind(of:))
        }
        #expect(kind("Movie.mp4.download") == .safariBundle)
        #expect(kind("setup.dmg.crdownload") == .chromium)
        #expect(kind("paper.pdf.part") == .firefox)
        #expect(kind("notes.txt") == nil)
        // The listing marks them with the item flag (T1), so the Model can show the badge and
        // the Status text without asking the detector again.
        let flagged = Set(items.filter { $0.flags.contains(.partialDownload) }.map(\.name))
        #expect(flagged == ["Movie.mp4.download", "setup.dmg.crdownload", "paper.pdf.part"])
        // So does the single-item snapshot.
        let part = try FileItemFactory().item(at: directory.url("paper.pdf.part"), details: [])
        let notes = try FileItemFactory().item(at: directory.url("notes.txt"), details: [])
        #expect(part.flags.contains(.partialDownload))
        #expect(!notes.flags.contains(.partialDownload))
    }

    @Test func foldersNamedLikeDownloadFilesAreNotFlagged() async throws {
        let directory = try TemporaryDirectory()
        try directory.createFolder("Parts.part")
        try directory.createFolder("Old.crdownload")
        try directory.createFile("Notes.download", size: 10)
        let items = try await DirectoryLister().items(in: directory.url)
        let flagged = Set(items.filter { $0.flags.contains(.partialDownload) }.map(\.name))
        #expect(flagged == ["Notes.download"])
    }

    @Test func safariBundlesReportTheirRecordedProgress() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.createFolder("Movie.mp4.download")
        try directory.createFile("Movie.mp4.download/Info.plist", data: try TestFiles.plist([
            "DownloadEntryProgressBytesSoFar": 12_582_912, "DownloadEntryProgressTotalToLoad": "83886080",
            "DownloadEntryURL": "https://example.com/Movie.mp4",
        ]))
        let progress = try #require(PartialDownloadDetector.bundleProgress(ofBundleAt: bundle))
        #expect(progress.bytesSoFar == 12_582_912)
        #expect(progress.totalBytes == 83_886_080)
        #expect(progress.sourceURL == URL(string: "https://example.com/Movie.mp4"))
        // The details loader reads it as a T2 detail.
        let details = ItemDetailsLoader().details(for: try FileItemFactory().item(at: bundle, details: []), keys: [.partialDownload],
                                                  usesNetworkPolicy: false)
        #expect(details.partialDownload == progress)
        // Bundles without a readable Info.plist have no recorded progress.
        let empty = try directory.createFolder("Empty.zip.download")
        #expect(PartialDownloadDetector.bundleProgress(ofBundleAt: empty) == nil)
        try directory.createFile("Broken.zip.download/Info.plist", contents: "not a plist")
        #expect(PartialDownloadDetector.bundleProgress(ofBundleAt: directory.url("Broken.zip.download")) == nil)
    }

    /// MAC-G052: the loaded progress travels on the item, so the Status text of a listed Safari
    /// bundle shows the bytes so far and the total.
    @Test func appliedDetailsCarryTheBundleProgressToTheStatusText() throws {
        let directory = try TemporaryDirectory()
        let bundle = try directory.createFolder("Movie.mp4.download")
        try directory.createFile("Movie.mp4.download/Info.plist", data: try TestFiles.plist([
            "DownloadEntryProgressBytesSoFar": 12_582_912, "DownloadEntryProgressTotalToLoad": 83_886_080,
            "DownloadEntryURL": "https://example.com/Movie.mp4",
        ]))
        try directory.createFile("setup.dmg.crdownload", size: 10)
        let factory = FileItemFactory()
        let loader = ItemDetailsLoader()
        // The Status column asks for the detail.
        let statusKeys = ItemDetailKeys.keys(for: [.availabilityStatus])
        #expect(statusKeys.isSuperset(of: [.cloudStatus, .partialDownload]))
        #expect(ItemDetailKeys.keys(for: [.cloudStatus]).contains(.partialDownload))

        var item = try factory.item(at: bundle, details: [])
        #expect(PartialDownloadDetector.recordedProgress(of: item) == nil)
        loader.details(for: item, keys: statusKeys, usesNetworkPolicy: false).apply(to: &item)
        let expected = PartialDownloadDetector.BundleProgress(bytesSoFar: 12_582_912, totalBytes: 83_886_080,
                                                              sourceURL: URL(string: "https://example.com/Movie.mp4"))
        #expect(PartialDownloadDetector.recordedProgress(of: item) == expected)
        #expect(item.extra[.partialDownloadBytesSoFar] == .size(12_582_912))
        #expect(item.extra[.partialDownloadTotalBytes] == .size(83_886_080))
        let formatter = SizeFormatter(locale: Locale(identifier: "en_US"))
        let done = formatter.string(fromByteCount: 12_582_912)
        let all = formatter.string(fromByteCount: 83_886_080)
        #expect(LocalizationOverride.withLanguage("en") { PartialDownloadDetector.statusText(for: item, sizeFormatter: formatter) }
            == "Incomplete download (\(done) of \(all))")
        #expect(LocalizationOverride.withLanguage("de") { PartialDownloadDetector.statusText(for: item, sizeFormatter: formatter) }
            == "Download unvollständig (\(done) von \(all))")
        // The single-item snapshot with every detail carries it as well.
        let snapshot = try factory.item(at: bundle, details: .all)
        #expect(PartialDownloadDetector.recordedProgress(of: snapshot) == expected)

        // A later load without a readable Info.plist clears the stale progress.
        try FileManager.default.removeItem(at: directory.url("Movie.mp4.download/Info.plist"))
        loader.details(for: item, keys: [.partialDownload], usesNetworkPolicy: false).apply(to: &item)
        #expect(PartialDownloadDetector.recordedProgress(of: item) == nil)
        #expect(item.extra[.partialDownloadBytesSoFar] == PropertyValue.none)
        #expect(LocalizationOverride.withLanguage("en") { PartialDownloadDetector.statusText(for: item) } == "Incomplete download")

        // Other partial downloads carry no progress values and keep the plain text.
        var chromium = try factory.item(at: directory.url("setup.dmg.crdownload"), details: [])
        loader.details(for: chromium, keys: statusKeys, usesNetworkPolicy: false).apply(to: &chromium)
        #expect(chromium.extra[.partialDownloadBytesSoFar] == nil)
        #expect(LocalizationOverride.withLanguage("de") { PartialDownloadDetector.statusText(for: chromium) } == "Download unvollständig")
    }

    @Test func statusAndBadgeTextsInBothLanguages() {
        let formatter = SizeFormatter(locale: Locale(identifier: "en_US"))
        let progress = PartialDownloadDetector.BundleProgress(bytesSoFar: 12_582_912, totalBytes: 83_886_080)
        let done = formatter.string(fromByteCount: 12_582_912)
        let all = formatter.string(fromByteCount: 83_886_080)
        #expect(LocalizationOverride.withLanguage("en") { PartialDownloadDetector.statusText(progress: progress, sizeFormatter: formatter) }
            == "Incomplete download (\(done) of \(all))")
        #expect(LocalizationOverride.withLanguage("de") { PartialDownloadDetector.statusText(progress: progress, sizeFormatter: formatter) }
            == "Download unvollständig (\(done) von \(all))")
        #expect(LocalizationOverride.withLanguage("en") { PartialDownloadDetector.statusText() } == "Incomplete download")
        // Without a total the plain text is shown.
        let partial = PartialDownloadDetector.BundleProgress(bytesSoFar: 100, totalBytes: nil)
        #expect(LocalizationOverride.withLanguage("de") { PartialDownloadDetector.statusText(progress: partial) } == "Download unvollständig")
        #expect(LocalizationOverride.withLanguage("en") { PartialDownloadDetector.badgeText } == "Partial download")
        #expect(LocalizationOverride.withLanguage("de") { PartialDownloadDetector.badgeText } == "Unvollständiger Download")
    }
}
