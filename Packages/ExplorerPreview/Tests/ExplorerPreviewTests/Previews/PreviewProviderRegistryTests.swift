import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// PANE-094…PANE-099: choosing and running renderers.
@Suite(.timeLimit(.minutes(3)))
struct PreviewProviderRegistryTests {
    static func quarantine(_ url: URL) {
        let value = "0083;66f5a1b2;Safari;"
        _ = value.withCString { setxattr(url.path, FileProbe.quarantineAttribute, $0, strlen($0), 0, 0) }
    }

    @Test func nothingSelectedIsEmpty() async {
        let (registry, _, _) = Registries.standard()
        #expect(await registry.render(.none, context: PreviewContext()).name == "empty")
    }

    @Test func multipleSelectionSummaryOrFocusedItem() async throws {
        // PANE-097.
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("a.txt", contents: "a")
        let item = await PreviewItem.file(url)
        let (registry, _, _) = Registries.standard()
        let summary = await registry.render(.multiple(count: 2, focused: item), context: PreviewContext())
        guard case .multiple(let count) = summary else { Issue.record("expected the summary"); return }
        #expect(count == 2)
        #expect(LocalizationOverride.withLanguage("en") { summary.presentation()?.message } == "2 items selected")
        let focused = await registry.render(.multiple(count: 2, focused: item),
                                            context: PreviewContext(settings: PreviewSettings(multipleSelection: .focusedItem)))
        #expect(focused.content?.providerID == .text)
    }

    @Test func foldersShowNoPreviewUnlessContentsAreOn() async throws {
        // PANE-097: "No preview available." by default; count and 9-image mosaic with the setting.
        let folder = try TemporaryDirectory()
        for index in 0..<12 { try Fixtures.writeImage(to: folder.url("img\(index).png")) }
        try folder.createFile("notes.txt", contents: "x")
        let (registry, _, _) = Registries.standard()
        let item = await PreviewItem.file(folder.url)
        let off = await registry.render(item, context: PreviewContext())
        #expect(off.name == "folder")
        #expect(LocalizationOverride.withLanguage("en") { off.presentation()?.message } == "No preview available.")
        let on = await registry.render(item, context: PreviewContext(settings: PreviewSettings(folderContents: true)))
        let summary = try #require(on.content as? FolderSummaryContent)
        #expect(summary.itemCount == 13)
        #expect(summary.thumbnails.count == 9)
        #expect(LocalizationOverride.withLanguage("en") { summary.countText } == "13 items")
    }

    @Test func unknownBinariesHaveNoPreview() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("blob.bin", data: Data([0, 1, 2, 3, 0xFF]))
        let (registry, _, _) = Registries.standard()
        let state = await registry.render(await PreviewItem.file(url), context: PreviewContext())
        #expect(state.name == "unsupported")
        #expect(LocalizationOverride.withLanguage("de") { state.presentation()?.message } == "Keine Vorschau verfügbar.")
    }

    @Test func throwingProviderNamesThePreviewerAndOffersTryAgain() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("a.fake", contents: "x")
        let provider = FakeProvider(displayName: "Fake", error: PreviewError.failed(ExplorerError(.corrupt)))
        let registry = PreviewProviderRegistry(providers: [provider])
        let state = await registry.render(await PreviewItem.file(url), context: PreviewContext())
        guard case .error(let previewer) = state else { Issue.record("expected an error, got \(state.name)"); return }
        #expect(previewer == "Fake")
        let presentation = try #require(LocalizationOverride.withLanguage("en") { state.presentation() })
        #expect(presentation.message == "This file can’t be previewed because of an error in the Fake previewer.")
        #expect(presentation.actions == [.tryAgain])
        #expect(presentation.symbolName == "exclamationmark.triangle")
    }

    @Test func datalessFilesOfferDownloadNow() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("cloud.txt", contents: "x")
        let registry = PreviewProviderRegistry(providers: [FakeProvider()])
        var item = await PreviewItem.file(url)
        item.isDataless = true
        item.cloudProviderName = "iCloud Drive"
        let state = await registry.render(item, context: PreviewContext())
        let presentation = try #require(LocalizationOverride.withLanguage("en") { state.presentation() })
        // DEV-067: "Download to preview" with the Download button; PANE-094: the provider sentence.
        #expect(presentation.message == "Download to preview")
        #expect(presentation.detail == "This file is stored in iCloud Drive. Download it to preview.")
        #expect(presentation.actions == [.downloadNow])
        #expect(LocalizationOverride.withLanguage("en") { PreviewStateAction.downloadNow.title } == "Download Now")
        #expect(presentation.symbolName == "icloud.and.arrow.down")
        let german = try #require(LocalizationOverride.withLanguage("de") { state.presentation() })
        #expect(german.message == "Zum Anzeigen der Vorschau laden")
        #expect(german.detail == "Diese Datei ist in iCloud Drive gespeichert. Lade sie, um eine Vorschau anzuzeigen.")
        #expect(LocalizationOverride.withLanguage("de") { PreviewStateAction.downloadNow.title } == "Jetzt laden")
    }

    @Test @MainActor func thePaneShowsDownloadToPreviewWithTheDownloadButton() async throws {
        // DEV-067: the preview pane of a cloud-only file; nothing is read, [Download Now] asks the host.
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("cloud.txt", contents: "x")
        let provider = FakeProvider()
        let pane = PreviewPaneViewController(registry: PreviewProviderRegistry(providers: [provider]), conditions: .testing())
        let delegate = RecordingPaneDelegate()
        pane.delegate = delegate
        _ = ViewTesting.window(for: pane)
        var item = await PreviewItem.file(url)
        item.isDataless = true
        item.cloudProviderName = "iCloud Drive"
        pane.show(.single(item))
        await pane.waitForRender()
        #expect(pane.state.name == "offline")
        // The view follows the process language; the wording of both languages is checked above.
        #expect(pane.stateViewForTesting.messageField.stringValue == loc("preview.state.downloadToPreview"))
        #expect(pane.stateViewForTesting.detailField.stringValue == loc("preview.state.offline \("iCloud Drive")"))
        let button = try #require(pane.stateViewForTesting.button(for: .downloadNow))
        #expect(button.title == PreviewStateAction.downloadNow.title)
        button.performClick(nil)
        #expect(delegate.downloads.map(\.url) == [item.url])
        #expect(provider.calls.count == 0, "a cloud-only file is never read")
    }

    @Test func unreadableFilesShowThePermissionMessage() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("secret.txt", contents: "x")
        try folder.setPermissions("secret.txt", 0o000)
        defer { try? folder.setPermissions("secret.txt", 0o644) }
        let registry = PreviewProviderRegistry(providers: [FakeProvider()])
        let state = await registry.render(await PreviewItem.file(url), context: PreviewContext())
        guard case .noPermission(let privacy) = state else { Issue.record("expected noPermission, got \(state.name)"); return }
        #expect(!privacy)
        #expect(LocalizationOverride.withLanguage("en") { state.presentation()?.message } == "MacExplorer doesn’t have permission to read this file.")
    }

    @Test func privacyDenialsOfferThePrivacySettings() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("tcc.txt", contents: "x")
        let registry = PreviewProviderRegistry(providers: [FakeProvider(error: ExplorerError(.privacyDenied))])
        let state = await registry.render(await PreviewItem.file(url), context: PreviewContext())
        guard case .noPermission(let privacy) = state else { Issue.record("expected noPermission"); return }
        #expect(privacy)
        #expect(state.presentation()?.actions == [.openPrivacySettings])
    }

    @Test func quarantinedHTMLIsBlockedUntilPreviewAnyway() async throws {
        // PANE-095.
        let folder = try TemporaryDirectory()
        let html = try folder.createFile("download.html", contents: "<p>hi</p>")
        Self.quarantine(html)
        let permissions = PreviewSessionPermissions()
        let (registry, _, _) = Registries.standard(permissions: permissions)
        let item = await PreviewItem.file(html)
        let blocked = await registry.render(item, context: PreviewContext())
        #expect(blocked.name == "blockedQuarantine")
        #expect(await registry.isBlockedByQuarantine(item, settings: PreviewSettings()))
        let presentation = try #require(LocalizationOverride.withLanguage("en") { blocked.presentation() })
        #expect(presentation.actions == [.previewAnyway, .open])
        #expect(presentation.symbolName == "exclamationmark.shield")
        #expect(LocalizationOverride.withLanguage("de") { blocked.presentation()?.message }?.hasPrefix("Die Datei, die du in der Vorschau anzeigen möchtest") == true)
        permissions.allowPreview(of: html)
        #expect(await registry.render(item, context: PreviewContext()).content?.providerID == .web)
        #expect(!(await registry.isBlockedByQuarantine(item, settings: PreviewSettings())))
    }

    @Test func quarantinedPDFsAndImagesPreviewNormally() async throws {
        let folder = try TemporaryDirectory()
        let pdf = try PDFFixtures.write(to: folder.url("download.pdf"), pages: 1)
        let jpeg = try Fixtures.writeImage(to: folder.url("download.jpg"), type: .jpeg)
        Self.quarantine(pdf)
        Self.quarantine(jpeg)
        let (registry, _, _) = Registries.standard()
        #expect(await registry.render(await PreviewItem.file(pdf), context: PreviewContext()).content?.providerID == .pdf)
        #expect(await registry.render(await PreviewItem.file(jpeg), context: PreviewContext()).content?.providerID == .image)
    }

    @Test func blockingCanBeTurnedOffAndUnblockTakesEffectAtOnce() async throws {
        let folder = try TemporaryDirectory()
        let html = try folder.createFile("page.html", contents: "<p>hi</p>")
        Self.quarantine(html)
        let (registry, _, _) = Registries.standard()
        let item = await PreviewItem.file(html)
        let off = await registry.render(item, context: PreviewContext(settings: PreviewSettings(blockDownloadedWebFiles: false)))
        #expect(off.content?.providerID == .web)
        #expect(await registry.render(item, context: PreviewContext()).name == "blockedQuarantine")
        removexattr(html.path, FileProbe.quarantineAttribute, 0)
        #expect(await registry.render(item, context: PreviewContext()).content?.providerID == .web)
    }

    @Test func richPreviewsOffShowOnlyImagesAndThumbnails() async throws {
        // PANE-096.
        let folder = try TemporaryDirectory()
        let pdf = try PDFFixtures.write(to: folder.url("doc.pdf"), pages: 1)
        let text = try folder.createFile("notes.txt", contents: "hello")
        let png = try Fixtures.writeImage(to: folder.url("pic.png"))
        let (registry, _, _) = Registries.standard()
        let off = PreviewContext(settings: PreviewSettings(showRichPreviews: false))
        #expect(await registry.render(await PreviewItem.file(pdf), context: off).content?.providerID == .thumbnail)
        #expect(await registry.render(await PreviewItem.file(text), context: off).content?.providerID == .thumbnail)
        #expect(await registry.render(await PreviewItem.file(png), context: off).content?.providerID == .image)
        #expect(await registry.render(await PreviewItem.file(pdf), context: PreviewContext()).content?.providerID == .pdf)
        #expect(await registry.render(await PreviewItem.file(text), context: PreviewContext()).content?.providerID == .text)
    }

    @Test func largeFilesOnNetworkVolumesWaitForLoadPreview() async throws {
        // PANE-099: files above the auto-load limit show [Load Preview].
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("big.txt", data: Data(repeating: 0x61, count: 2_000_000))
        let registry = PreviewProviderRegistry(providers: [TextPreviewProvider()])
        let item = await PreviewItem.file(url, volumeClass: .network)
        let settings = PreviewSettings(networkAutoLoadLimitMB: 1)
        let state = await registry.render(item, context: PreviewContext(settings: settings))
        guard case .tooLarge(let size) = state else { Issue.record("expected tooLarge, got \(state.name)"); return }
        #expect(size == 2_000_000)
        #expect(state.presentation()?.actions == [.loadPreview])
        let loaded = await registry.render(item, context: PreviewContext(settings: settings), options: [.ignoresSizeLimit])
        #expect(loaded.content?.providerID == .text)
        // Local volumes load automatically.
        #expect(await registry.render(await PreviewItem.file(url), context: PreviewContext(settings: settings)).content != nil)
    }

    @Test func slowNetworkRendersTimeOut() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("slow.txt", contents: "x")
        let registry = PreviewProviderRegistry(providers: [FakeProvider(delay: .seconds(5))])
        let item = await PreviewItem.file(url, volumeClass: .network)
        let clock = ContinuousClock()
        let start = clock.now
        let state = await registry.render(item, context: PreviewContext(settings: PreviewSettings(networkTimeout: .milliseconds(200))))
        #expect(state.name == "timedOut")
        #expect(clock.now - start < .seconds(2))
        #expect(LocalizationOverride.withLanguage("en") { state.presentation()?.message } == "Preview is taking too long.")
        #expect(state.presentation()?.actions == [.tryAgain])
        // Local volumes have no time limit.
        let local = await PreviewProviderRegistry(providers: [FakeProvider(delay: .milliseconds(300))])
            .render(await PreviewItem.file(url), context: PreviewContext(settings: PreviewSettings(networkTimeout: .milliseconds(100))))
        #expect(local.content != nil)
    }

    @Test func theDeadlineDoesNotWaitForBlockingWork() async throws {
        // PANE-099: a read that ignores cancellation (a hung network volume) must not delay the
        // "Preview is taking too long." state.
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("hung.txt", contents: "x")
        let registry = PreviewProviderRegistry(providers: [BlockingProvider(seconds: 3)])
        let item = await PreviewItem.file(url, volumeClass: .network)
        let clock = ContinuousClock()
        let start = clock.now
        let state = await registry.render(item, context: PreviewContext(settings: PreviewSettings(networkTimeout: .milliseconds(200))))
        #expect(state.name == "timedOut")
        #expect(clock.now - start < .seconds(2))
    }

    @Test func timeoutRaceReturnsTheResultOrNil() async throws {
        let fast = try await PreviewProviderRegistry.withTimeout(.seconds(5)) { 42 }
        #expect(fast == 42)
        let slow = try await PreviewProviderRegistry.withTimeout(.milliseconds(50)) { () async throws -> Int in
            try await Task.sleep(for: .seconds(5))
            return 1
        }
        #expect(slow == nil)
        await #expect(throws: PreviewError.self) {
            _ = try await PreviewProviderRegistry.withTimeout(.seconds(5)) { () async throws -> Int in throw PreviewError.unsupported(.noRenderer) }
        }
        let task = Task { try await PreviewProviderRegistry.withTimeout(.seconds(5)) { () async throws -> Int in
            try await Task.sleep(for: .seconds(5))
            return 1
        } }
        task.cancel()
        await #expect(throws: CancellationError.self) { _ = try await task.value }
    }

    @Test func cancellationStopsTheRender() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("a.txt", contents: "x")
        let provider = FakeProvider(delay: .seconds(10))
        let registry = PreviewProviderRegistry(providers: [provider])
        let item = await PreviewItem.file(url)
        let task = Task { await registry.render(item, context: PreviewContext()) }
        try await eventually { provider.calls.count == 1 }
        task.cancel()
        #expect(await task.value.name == "empty")
    }

    @Test func missingFilesHaveNoPreview() async {
        let registry = PreviewProviderRegistry(providers: [FakeProvider()])
        let state = await registry.render(PreviewItem(url: URL(fileURLWithPath: "/tmp/does-not-exist-\(UUID().uuidString).txt")), context: PreviewContext())
        #expect(state.name == "unsupported")
    }

    @Test func providerOrderAndIdentifiers() {
        let (registry, _, _) = Registries.standard(archive: FakeArchiveListing())
        func id(_ name: String) -> PreviewProviderID? { registry.provider(for: PreviewItem(url: URL(fileURLWithPath: "/tmp/\(name)")), settings: PreviewSettings())?.id }
        #expect(id("a.png") == .image)
        #expect(id("a.pdf") == .pdf)
        #expect(id("a.txt") == .text)
        #expect(id("a.swift") == .text)
        #expect(id("a.json") == .json)
        #expect(id("a.plist") == .propertyList)
        #expect(id("a.xml") == .xml)
        #expect(id("a.csv") == .table)
        #expect(id("a.md") == .markdown)
        #expect(id("a.svg") == .svg)
        #expect(id("a.html") == .web)
        #expect(id("a.eml") == .mail)
        #expect(id("a.webloc") == .link)
        #expect(id("a.lnk") == .link)
        #expect(id("a.ttf") == .font)
        #expect(id("a.mp4") == .media)
        #expect(id("a.mp3") == .media)
        #expect(id("a.stl") == .model)
        #expect(id("a.zip") == .archive)
        #expect(id("a.docx") == .quickLook)
        #expect(id("a.gcode") == .gcode)
        #expect(id("a.bin") == nil)
        #expect(registry.provider(withID: .thumbnail) != nil)
    }

    @Test func previewItemFromAFileItem() {
        let file = FileItem(url: URL(fileURLWithPath: "/tmp/a.txt"), kind: .file, contentType: .plainText, size: 3, flags: [.dataless, .quarantined])
        let volume = VolumeInfo(mountPoint: URL(fileURLWithPath: "/Volumes/nas"), name: "nas", fileSystemType: "smbfs", volumeClass: .network)
        let item = PreviewItem(item: file, displayName: "a", volume: volume, cloudProviderName: "OneDrive")
        #expect(item.isDataless)
        #expect(item.isQuarantined == true)
        #expect(item.volumeClass == .network)
        #expect(item.displayName == "a")
        #expect(PreviewSelection(items: []) == .none)
        #expect(PreviewSelection(items: [item]) == .single(item))
        #expect(PreviewSelection(items: [item, item], focusedIndex: 1) == .multiple(count: 2, focused: item))
    }

    @Test func settingsFromAppSettings() {
        let settings = PreviewSettings(settings: AppSettings())
        #expect(settings.showRichPreviews)
        #expect(settings.blockDownloadedWebFiles)
        #expect(!settings.folderContents)
        #expect(settings.multipleSelection == .summary)
        #expect(settings.networkAutoLoadLimitMB == 50)
        #expect(settings.networkTimeout == .seconds(10))
        #expect(settings.spinnerDelay == .milliseconds(300))
        #expect(settings.textByteLimit == 2 * 1024 * 1024)
    }

    @Test func sessionPermissionsAreCleared() {
        let permissions = PreviewSessionPermissions()
        let url = URL(fileURLWithPath: "/tmp/a.html")
        permissions.allowPreview(of: url)
        permissions.allowRemoteContent(for: url)
        #expect(permissions.isPreviewAllowed(for: url))
        #expect(permissions.isRemoteContentAllowed(for: url))
        permissions.reset()
        #expect(!permissions.isPreviewAllowed(for: url))
        #expect(!permissions.isRemoteContentAllowed(for: url))
    }
}

/// PANE-094: the state messages.
struct PreviewStateTests {
    @Test func everyStateHasAStaticTextMessage() {
        let states: [PreviewState] = [.empty, .loading, .unsupported(.noRenderer), .folder(URL(fileURLWithPath: "/")), .error(previewer: "X"),
                                      .blockedQuarantine, .tooLarge(1), .timedOut, .multiple(3), .offline(provider: "OneDrive"),
                                      .noPermission(privacyProtected: true)]
        for state in states {
            for language in ["en", "de"] {
                let presentation = LocalizationOverride.withLanguage(language) { state.presentation() }
                #expect(presentation?.message.isEmpty == false, "\(state.name) \(language)")
            }
        }
        #expect(PreviewState.content(FakeContent(providerID: .text, item: PreviewItem(url: URL(fileURLWithPath: "/tmp/a")))).presentation() == nil)
    }

    @Test func symbolsFollowThePlan() {
        #expect(PreviewState.unsupported(.noRenderer).presentation()?.symbolName == "doc.questionmark")
        #expect(PreviewState.error(previewer: "X").presentation()?.symbolName == "exclamationmark.triangle")
        #expect(PreviewState.offline(provider: "X").presentation()?.symbolName == "icloud.and.arrow.down")
        #expect(PreviewState.noPermission(privacyProtected: false).presentation()?.symbolName == "lock")
        #expect(PreviewState.noPermission(privacyProtected: false).presentation()?.actions.isEmpty == true)
        #expect(PreviewState.loading.presentation()?.showsSpinner == true)
    }

    @Test func actionTitlesInBothLanguages() {
        let english = LocalizationOverride.withLanguage("en") { PreviewStateAction.allCases.map(\.title) }
        #expect(english == ["Try Again", "Download Now", "Open Privacy Settings", "Preview Anyway", "Open", "Load Preview"])
        let german = LocalizationOverride.withLanguage("de") { PreviewStateAction.allCases.map(\.title) }
        #expect(german == ["Erneut versuchen", "Jetzt laden", "Datenschutzeinstellungen öffnen", "Trotzdem anzeigen", "Öffnen", "Vorschau laden"])
    }
}

/// A renderer that blocks on a queue and ignores cancellation (a hung network read).
struct BlockingProvider: PreviewProvider {
    let id = PreviewProviderID("blocking")
    let displayName = "Blocking"
    let seconds: Double
    func canPreview(_ item: PreviewItem) -> Bool { true }
    func prepare(_ item: PreviewItem, context: PreviewContext) async throws -> any PreviewContent {
        let seconds = seconds
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue(label: "de.macexplorer.tests.blocking").asyncAfter(deadline: .now() + seconds) { continuation.resume() }
        }
        return FakeContent(providerID: id, item: item)
    }
}
