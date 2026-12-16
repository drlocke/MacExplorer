import ExplorerCore
import ExplorerFileSystem
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// Folder and package sizes in the Size column (VIEW-029), "Calculate all sizes" per folder
/// (VIEWS-G252) and the suspension of size walks by tab tier and resource pressure (TABS-G12,
/// TABS-G15).
@MainActor
@Suite("Folder size acceptance", .timeLimit(.minutes(3)), .limitedConcurrency) struct FolderSizeAcceptanceTests {
    static let mebibyte: Int64 = 1_048_576

    /// Documents with a folder of 3 × 1 MiB files, an app of 2 MiB and two plain files.
    private func makeFixture(settings: [String: SettingValue] = [:]) async throws -> ModelFixture {
        let fixture = try await ModelFixture.make(settings: settings)
        let documents = fixture.home + "/Documents"
        fixture.fileSystem.addFolder(documents + "/Reports")
        for name in ["a.bin", "b.bin", "c.bin"] { fixture.fileSystem.addFile(documents + "/Reports/" + name, size: Self.mebibyte) }
        fixture.fileSystem.add(FileItem(url: URL(filePath: documents + "/Tool.app", directoryHint: .isDirectory), kind: .package, typeDescription: "Application"))
        fixture.fileSystem.addFile(documents + "/Tool.app/Contents/MacOS/Tool", size: 2 * Self.mebibyte)
        fixture.fileSystem.addFile(documents + "/small.txt", size: 100)
        fixture.fileSystem.addFile(documents + "/large.mov", size: 5 * Self.mebibyte)
        return fixture
    }

    /// Shows the Size column with every row visible.
    private func showSizes(in tab: TabModel) {
        tab.metadata.setColumns([.name, .dateModified, .type, .size])
        tab.metadata.update(visible: tab.contents.snapshot.items.map(\.id))
    }

    private func size(_ tab: TabModel, _ id: ItemID) -> Int64? {
        if case .size(let bytes)? = tab.directory?.extendedValue(of: id, key: .size) { return bytes }
        return nil
    }

    // MARK: VIEW-029

    @Test func foldersStayBlankWhilePackagesShowCalculatingAndThenTheirSize() async throws {
        let fixture = try await makeFixture()
        let gate = fixture.fakes.folderSizes.hold(fixture.home + "/Documents/Tool.app")
        defer { gate.open() }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let tool = fixture.id("Documents/Tool.app")
        let reports = fixture.id("Documents/Reports")
        showSizes(in: tab)

        try await eventuallyOnMain("the app is measured") { tab.folderSizes.placeholderText(for: tool) != nil }
        #expect(tab.folderSizes.placeholderText(for: tool) == SizeFormatter.calculatingText)
        LocalizationOverride.withLanguage("en") { #expect(SizeFormatter.calculatingText == "Calculating…") }
        LocalizationOverride.withLanguage("de") { #expect(SizeFormatter.calculatingText.replacingOccurrences(of: "\u{00A0}", with: " ") == "Wird berechnet …") }
        #expect(tab.folderSizes.placeholderText(for: reports) == nil, "folders are blank by default")
        #expect(size(tab, reports) == nil)
        #expect(!fixture.fakes.folderSizes.startedWalks.contains(reports.rawValue), "no folder walk by default")

        gate.open()
        try await eventuallyOnMain("the app's recursive size") { size(tab, tool) == 2 * Self.mebibyte }
        #expect(tab.folderSizes.placeholderText(for: tool) == nil)
        #expect(tab.folderSizes.size(of: tool) == 2 * Self.mebibyte)
    }

    @Test func calculatingFolderSizesShowsTheRecursiveSizeAndFollowsChanges() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.viewCalculateFolderSizes.name: .bool(true)])
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let reports = fixture.id("Documents/Reports")
        showSizes(in: tab)

        try await eventuallyOnMain("the folder size") { size(tab, reports) == 3 * Self.mebibyte }
        let formatter = SizeFormatter(units: .binary, locale: Locale(identifier: "en_US"))
        #expect(formatter.string(fromByteCount: 3 * Self.mebibyte) == "3.00 MB")

        // Adding a file to the folder updates its size (the old one stays meanwhile).
        try await eventuallyOnMain("the visible folder is watched") { fixture.fakes.watcher.contentSubscriptionCount(for: fixture.home + "/Documents/Reports") > 0 }
        fixture.fileSystem.addFile(fixture.home + "/Documents/Reports/d.bin", size: Self.mebibyte)
        fixture.fakes.watcher.sendChanges(DirectoryChangeSet(added: [URL(filePath: fixture.home + "/Documents/Reports/d.bin")]),
                                          in: fixture.home + "/Documents/Reports")
        try await eventuallyOnMain("the change is noticed") { fixture.fakes.folderSizes.invalidatedPaths.contains(reports.rawValue) }
        #expect(size(tab, reports) == 3 * Self.mebibyte, "the old size stays until the new one is known")
        fixture.scheduler.advance(by: FolderSizeScheduler.changeDelay + 0.1)
        try await eventuallyOnMain("the new size") { size(tab, reports) == 4 * Self.mebibyte }

        // Turning the setting off blanks folder cells again; the app keeps its size.
        try await fixture.set(false, for: AppSettings.Keys.viewCalculateFolderSizes)
        try await eventuallyOnMain("folder cells are blank") { size(tab, reports) == nil }
        #expect(tab.folderSizes.placeholderText(for: reports) == nil)
        #expect(size(tab, fixture.id("Documents/Tool.app")) == 2 * Self.mebibyte)
    }

    @Test func pendingSizesSortAfterKnownSizes() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.viewCalculateFolderSizes.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Pending")
        fixture.fileSystem.addFile(fixture.home + "/Documents/Pending/x.bin", size: 1)
        let gate = fixture.fakes.folderSizes.hold(fixture.home + "/Documents/Pending")
        defer { gate.open() }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        // The folder's view resolves after its first listing; the sort is changed after that.
        try await eventuallyOnMain("the view is resolved") { tab.resolvedView.resolution != nil }
        tab.updateView { $0.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: true)] }
        showSizes(in: tab)

        // Folders stay together (on top, D-01, and in Windows' own ascending order alike); among
        // them the measured folder comes first, the pending one sorts like a missing value.
        // The package is a file and sorts by its measured size.
        let names = { tab.contents.snapshot.items.map(\.name) }
        try await eventuallyOnMain("known sizes are sorted, the pending folder last: \(names())") {
            fixture.scheduler.advance(by: FolderSizeScheduler.arrangementDelay)
            return names() == ["Reports", "Pending", "small.txt", "Tool.app", "large.mov"]
        }
        #expect(tab.folderSizes.placeholderText(for: fixture.id("Documents/Pending")) == SizeFormatter.calculatingText)

        // Once known, the folder takes its place (1 byte: first).
        gate.open()
        try await eventuallyOnMain("the measured folder moves: \(names())") {
            fixture.scheduler.advance(by: FolderSizeScheduler.arrangementDelay)
            return names() == ["Pending", "Reports", "small.txt", "Tool.app", "large.mov"]
        }
    }

    @Test func datalessFoldersShowADashAndAreNeverWalked() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.viewCalculateFolderSizes.name: .bool(true)])
        fixture.fileSystem.addFolder(fixture.home + "/Documents/Cloud", flags: [.dataless])
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let cloud = fixture.id("Documents/Cloud")
        showSizes(in: tab)

        try await eventuallyOnMain("the dataless folder") { tab.folderSizes.placeholderText(for: cloud) != nil }
        #expect(tab.folderSizes.placeholderText(for: cloud) == ValueFormatter.unavailableText)
        LocalizationOverride.withLanguage("en") { #expect(ValueFormatter.unavailableText == "—") }
        try await eventuallyOnMain { size(tab, fixture.id("Documents/Reports")) != nil }
        #expect(!fixture.fakes.folderSizes.startedWalks.contains(cloud.rawValue), "nothing is enumerated")
    }

    // MARK: VIEWS-G252

    @Test func calculateAllSizesAppliesToItsFolderOnly() async throws {
        let fixture = try await makeFixture()
        fixture.fileSystem.addFolder(fixture.home + "/Downloads/Installers")
        fixture.fileSystem.addFile(fixture.home + "/Downloads/Installers/setup.pkg", size: 7)
        let window = try await fixture.openWindow(at: "Documents")
        let documents = try #require(window.activeTab)
        showSizes(in: documents)
        let downloads = window.openTab(at: fixture.location("Downloads"), activate: false)
        try await fixture.waitUntilLoaded(downloads)

        #expect(!documents.folderSizes.calculatesFolderSizes)
        try await eventuallyOnMain("the view is resolved") { documents.resolvedView.resolution != nil }
        let on = await documents.folderSizes.setCalculatesAllSizes(true)
        #expect(on)
        #expect(documents.viewSettings.calculateFolderSizes == true)
        #expect(!fixture.dialogs.calls.contains { if case .showAlert = $0 { true } else { false } }, "a local folder does not ask")
        try await eventuallyOnMain("Documents' folders are measured") { size(documents, fixture.id("Documents/Reports")) == 3 * Self.mebibyte }

        // Another folder keeps blank folder sizes while the global setting is off.
        window.select(downloads)
        try await fixture.waitUntilLoaded(downloads)
        showSizes(in: downloads)
        await fixture.settle()
        #expect(!downloads.folderSizes.calculatesFolderSizes)
        #expect(downloads.folderSizes.placeholderText(for: fixture.id("Downloads/Installers")) == nil)
        #expect(size(downloads, fixture.id("Downloads/Installers")) == nil)
        #expect(!fixture.fakes.folderSizes.startedWalks.contains(fixture.id("Downloads/Installers").rawValue))

        // Unchecking it again blanks the folder cells.
        window.select(documents)
        await documents.folderSizes.setCalculatesAllSizes(false)
        try await eventuallyOnMain { size(documents, fixture.id("Documents/Reports")) == nil }
    }

    @Test func onANetworkVolumeCalculateAllSizesAsksFirst() async throws {
        let fixture = try await ModelFixture.make()
        let share = FakeVolumeEvents.volume(name: "Projects", mountPoint: "/Volumes/Projects", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/Projects"), volumeClass: .network)
        try await fixture.setVolumes([share])
        fixture.fileSystem.setVolume(VolumeInfo(mountPoint: URL(filePath: "/Volumes/Projects", directoryHint: .isDirectory), name: "Projects",
                                                fileSystemType: "smbfs", isLocal: false, volumeClass: .network))
        fixture.fileSystem.addFolder("/Volumes/Projects/Plans/Drawings")
        fixture.fileSystem.addFile("/Volumes/Projects/Plans/Drawings/site.pdf", size: 4_096)
        let window = await fixture.app.openWindow(at: .folderLocation(URL(filePath: "/Volumes/Projects/Plans", directoryHint: .isDirectory)))
        let tab = try #require(window.activeTab)
        try await fixture.waitUntilLoaded(tab)
        showSizes(in: tab)
        try await eventuallyOnMain("the view is resolved") { tab.resolvedView.resolution != nil }
        #expect(tab.folderSizes.needsConfirmationToCalculate)

        // Cancel leaves it unchecked.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        let cancelled = await tab.folderSizes.setCalculatesAllSizes(true)
        #expect(!cancelled)
        #expect(tab.viewSettings.calculateFolderSizes == nil)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("the confirmation: \(fixture.dialogs.calls)")
            return
        }
        #expect(request.message == FolderSizeScheduler.networkConfirmationText)
        #expect(request.buttons.map(\.id) == ["calculate", "cancel"])
        LocalizationOverride.withLanguage("en") {
            #expect(FolderSizeScheduler.networkConfirmationText
                == "Calculating folder sizes on a network volume can take a long time and slow down the server. Calculate anyway?")
            #expect(FolderSizeScheduler.calculateButtonTitle == "Calculate")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FolderSizeScheduler.networkConfirmationText
                == "Das Berechnen von Ordnergrößen auf einem Netzwerkvolume kann lange dauern und den Server verlangsamen. Trotzdem berechnen?")
            #expect(FolderSizeScheduler.calculateButtonTitle == "Berechnen")
        }
        await fixture.settle()
        #expect(fixture.fakes.folderSizes.startedWalks.isEmpty, "nothing is measured on the share")

        // Calculate turns it on for this folder.
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "calculate") }
        #expect(await tab.folderSizes.setCalculatesAllSizes(true))
        #expect(tab.viewSettings.calculateFolderSizes == true)
        try await eventuallyOnMain("the share's folder is measured") {
            size(tab, ItemID(url: URL(filePath: "/Volumes/Projects/Plans/Drawings"))) == 4_096
        }
    }

    // MARK: TABS-G12, TABS-G15

    @Test func walksPauseOutsideTheForegroundAndContinueWithTheirProgress() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.viewCalculateFolderSizes.name: .bool(true)])
        let reportsPath = fixture.home + "/Documents/Reports"
        let gate = fixture.fakes.folderSizes.hold(reportsPath)
        defer { gate.open() }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let reports = fixture.id("Documents/Reports")
        showSizes(in: tab)
        try await eventuallyOnMain("the walk reports progress") { tab.folderSizes.progress(of: reports) != nil }
        let progress = try #require(tab.folderSizes.progress(of: reports))
        #expect(!progress.isComplete)

        // Another tab comes to the front: the background tab's walk stops, its progress stays.
        let other = window.openTab(at: fixture.location("Downloads"), activate: true)
        try await fixture.waitUntilLoaded(other)
        try await eventuallyOnMain("the background tab pauses") { tab.folderSizes.isPaused }
        try await eventuallyOnMain("the walk was cancelled") { fixture.fakes.folderSizes.cancelledWalks.contains(reportsPath) || fixture.fakes.folderSizes.activeWalkCount == 0 }
        #expect(tab.folderSizes.progress(of: reports) == progress)
        #expect(tab.folderSizes.placeholderText(for: reports) == SizeFormatter.calculatingText)
        #expect(tab.metadata.isSuspended, "warm tabs load no extended values either")
        let walks = fixture.fakes.folderSizes.startedWalks.filter { $0 == reportsPath }.count

        // Shown again, the walk continues and completes.
        window.select(tab)
        try await eventuallyOnMain("the walk continues") { fixture.fakes.folderSizes.startedWalks.filter { $0 == reportsPath }.count == walks + 1 }
        #expect(!tab.folderSizes.isPaused && !tab.metadata.isSuspended)
        gate.open()
        try await eventuallyOnMain("the size is known") { size(tab, reports) == 3 * Self.mebibyte }
    }

    @Test func thermalPressurePausesWalksUntilItClears() async throws {
        let fixture = try await makeFixture(settings: [AppSettings.Keys.viewCalculateFolderSizes.name: .bool(true)])
        let reportsPath = fixture.home + "/Documents/Reports"
        let gate = fixture.fakes.folderSizes.hold(reportsPath)
        defer { gate.open() }
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        showSizes(in: tab)
        try await eventuallyOnMain("the walk runs") { fixture.fakes.folderSizes.startedWalks.contains(reportsPath) }

        fixture.app.resources.handle(thermalState: .serious)
        #expect(fixture.app.resources.pausesFolderSizes)
        #expect(fixture.app.resources.thumbnailConcurrency == 1, "visible thumbnails load one at a time")
        #expect(!fixture.app.resources.allowsPrefetch)
        try await eventuallyOnMain("the walk pauses") { tab.folderSizes.isPaused }
        // A package added meanwhile is not walked while paused.
        let started = fixture.fakes.folderSizes.startedWalks.count
        tab.metadata.update(visible: tab.contents.snapshot.items.map(\.id))
        await fixture.settle()
        #expect(fixture.fakes.folderSizes.startedWalks.count == started)

        fixture.app.resources.handle(thermalState: .nominal)
        try await eventuallyOnMain("the walk continues") { !tab.folderSizes.isPaused && fixture.fakes.folderSizes.startedWalks.count > started }
        gate.open()
        try await eventuallyOnMain { size(tab, fixture.id("Documents/Reports")) == 3 * Self.mebibyte }

        // Memory pressure pauses walks too.
        fixture.app.resources.handle(memoryLevel: .warning)
        #expect(tab.folderSizes.isPaused)
        fixture.app.resources.handle(memoryLevel: .normal)
        #expect(!tab.folderSizes.isPaused)
    }
}
