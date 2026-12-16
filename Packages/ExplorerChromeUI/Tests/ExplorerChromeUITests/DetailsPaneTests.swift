import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerChromeUI

/// The details pane (PANE-070 … PANE-079, DEV-124, D-48) over the window's selection.
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct DetailsPaneTests {
    private func model(_ fixture: ChromeFixture, files: [String] = [], size: Int64 = 1_024) async throws -> (WindowModel, DetailsPaneModel) {
        fixture.installPaneHandlers()
        fixture.folders(["Documents"])
        fixture.files(files, size: size)
        let window = try await fixture.openWindow(at: "Documents")
        let model = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        model.setActive(true)
        return (window, model)
    }

    private func show(_ names: [String], in window: WindowModel, model: DetailsPaneModel, fixture: ChromeFixture) async throws {
        try fixture.select(names, in: window.activeTab)
        model.refreshNow()
        await model.waitForLoads()
        model.rebuild()
    }

    // MARK: One item (PANE-070, PANE-071)

    @Test func aFileShowsHeaderSubtitleActionsAndItsFamilyRows() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, model) = try await model(fixture, files: ["image.png"], size: 1_572_864)
        try await show(["image.png"], in: window, model: model, fixture: fixture)
        let content = model.content
        #expect(content.mode == .single)
        #expect(content.header.title == "image.png")
        let subtitle = try #require(content.header.subtitle)
        #expect(subtitle.contains("PNG file"))
        #expect(subtitle.contains(SizeFormatter(units: .binary, locale: LocalizationOverride.formattingLocale).string(fromByteCount: 1_572_864)))
        #expect(content.actions.map(\.command) == [.fileOpen, .shareShare, .fileQuickLook, .fileProperties])
        // The rows follow the family's lists (Appendix C §C.2.4); empty read-only values are left out.
        let family = PropertyCatalog.properties(for: .image)
        let familyOrder = family.detailsPane.filter { $0.section != .header }.flatMap(\.keys)
        let keys = content.rows.compactMap(\.key).filter { familyOrder.contains($0) }
        #expect(keys == familyOrder.filter { keys.contains($0) })
        let location = try #require(content.row(for: .folderPath))
        guard case .location(_, let target) = location.value else {
            Issue.record("Location is a link")
            return
        }
        #expect(target.folderURL?.lastPathComponent == "Documents")
        let tags = try #require(content.row(for: .tags))
        #expect(tags.isEditable)
        #expect(LocalizationOverride.withLanguage("en") { tags.placeholder ?? DetailsPaneEditing.placeholder(for: .tags) } != nil)
        #expect(content.sharingStatus != nil)
    }

    @Test func placeholdersAndValueTextsInBothLanguages() {
        LocalizationOverride.withLanguage("en") {
            #expect(DetailsPaneEditing.placeholder(for: .tags) == "Add a tag")
            #expect(DetailsPaneEditing.placeholder(for: .authors) == "Add an author")
            #expect(DetailsPaneEditing.placeholder(for: .comments) == "Add comments")
            #expect(DetailsPaneEditing.placeholder(for: .title) == "Add a title")
            #expect(DetailsPaneContent.Row(id: "x", label: "Size", value: .multipleValues).valueText == "Multiple values")
            #expect(DetailsPaneContent.Row(id: "x", label: "Size", value: .calculating).valueText == "Calculating…")
            #expect(DetailsPaneContent.Row(id: "x", label: "Size", value: .text("1.00 KB")).copyText == "Size: 1.00 KB")
            #expect(loc("detailsPane.sharing.notShared") == "Not shared")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(DetailsPaneEditing.placeholder(for: .tags) == "Tag hinzufügen")
            #expect(DetailsPaneEditing.placeholder(for: .authors) == "Autor hinzufügen")
            #expect(DetailsPaneContent.Row(id: "x", label: "Größe", value: .multipleValues).valueText == "Mehrere Werte")
            #expect(DetailsPaneContent.Row(id: "x", label: "Größe", value: .calculating).valueText == "Wird berechnet\u{00A0}…")
            #expect(loc("detailsPane.value.calculate") == "Berechnen")
            #expect(loc("detailsPane.sharing.notShared") == "Nicht geteilt")
            #expect(loc("detailsPane.accessibility.label") == "Detailbereich")
        }
    }

    @Test func theLocationValueNavigatesAndSelectsTheItem() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.folders(["Documents/Sub"])
        fixture.fileSystem.addFile(fixture.home + "/Documents/Sub/deep.txt")
        let (window, model) = try await model(fixture)
        _ = await window.activeTab?.navigate(to: fixture.location("Documents/Sub"))
        try await fixture.waitUntilLoaded(window.activeTab)
        try await show(["deep.txt"], in: window, model: model, fixture: fixture)
        guard case .location(_, let target)? = model.content.row(for: .folderPath)?.value else {
            Issue.record("Location is a link")
            return
        }
        _ = await window.activeTab?.navigate(to: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(window.activeTab)
        model.navigate(to: target)
        try await eventuallyOnMain { window.activeTab?.location.folderURL?.lastPathComponent == "Sub" }
    }

    @Test func extendedValuesLoadAndStaleSelectionsAreDropped() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, model) = try await model(fixture, files: ["a.pdf", "b.pdf"])
        fixture.fakes.metadata.setValues([.title: .string("Annual Report"), .pages: .integer(12)], for: fixture.home + "/Documents/a.pdf")
        fixture.fakes.metadata.setValues([.title: .string("Budget"), .pages: .integer(3)], for: fixture.home + "/Documents/b.pdf")
        // Twenty fast changes: only the last selection's values are shown.
        for index in 0..<20 {
            try fixture.select([index.isMultiple(of: 2) ? "a.pdf" : "b.pdf"], in: window.activeTab)
            model.refreshNow()
        }
        await model.waitForLoads()
        model.rebuild()
        #expect(model.content.header.title == "b.pdf")
        #expect(model.content.row(for: .title)?.valueText == "Budget")
        #expect(model.content.rows.contains { $0.key == .pages })
    }

    // MARK: Folders and nothing selected (PANE-077, D-48)

    @Test func localFoldersCalculateTheirSizeAutomatically() async throws {
        let fixture = try await ChromeFixture.make()
        let sizes = FakeFolderSizes()
        sizes.holds = true
        fixture.dependencies.folderSizes = sizes
        fixture.folders(["Documents/Projects"])
        let (window, model) = try await model(fixture)
        sizes.setResult(FolderSizeProgress(logicalSize: 2 * 1_048_576, fileCount: 7, folderCount: 2, isComplete: true), for: fixture.url("Documents/Projects"))
        try fixture.select(["Projects"], in: window.activeTab)
        model.refreshNow()
        #expect(model.content.row(for: .size)?.value == .calculating)
        sizes.release()
        await model.waitForLoads()
        model.rebuild()
        let size = SizeFormatter(units: .binary, locale: LocalizationOverride.formattingLocale).string(fromByteCount: 2 * 1_048_576)
        #expect(model.content.row(for: .size)?.value == .text(size))
        #expect(LocalizationOverride.withLanguage("en") { model.rebuild(); return model.content.row(for: .itemCount)?.valueText } == "9 items")
        // A new selection cancels and drops the calculation.
        try fixture.select([], in: window.activeTab)
        model.refreshNow()
        #expect(model.content.mode == .nothingSelected)
    }

    @Test func networkFoldersOfferCalculate() async throws {
        let fixture = try await ChromeFixture.make()
        let sizes = FakeFolderSizes()
        fixture.dependencies.folderSizes = sizes
        let share = FakeVolumeEvents.volume(name: "share", mountPoint: fixture.root, uuid: "NET", kind: .network, fileSystemType: "smbfs",
                                            remountURL: URL(string: "smb://nas.local/share"), volumeClass: .network)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [share])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        fixture.folders(["Documents/Remote"])
        let (window, model) = try await model(fixture)
        try await show(["Remote"], in: window, model: model, fixture: fixture)
        #expect(model.content.row(for: .size)?.value == .calculate)
        #expect(sizes.requests.isEmpty)
        model.requestSize(of: fixture.url("Documents/Remote"))
        await model.waitForLoads()
        #expect(sizes.requests.count == 1)
    }

    @Test func nothingSelectedShowsTheFolderItsCountAndFreeSpace() async throws {
        let fixture = try await ChromeFixture.make()
        var volume = FakeVolumeEvents.volume(name: "Data", mountPoint: fixture.root, uuid: "DATA", kind: .externalDisk)
        volume.capacity = VolumeCapacity(total: 100 * 1_073_741_824, available: 25 * 1_073_741_824)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [volume])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let (window, model) = try await model(fixture, files: ["a.txt", "b.txt"])
        try await fixture.waitUntilLoaded(window.activeTab)
        LocalizationOverride.withLanguage("en") {
            model.refreshNow()
            #expect(model.content.mode == .nothingSelected)
            #expect(model.content.header.subtitle == "2 items")
            #expect(model.content.row(for: .freeSpace)?.valueText == "25.0 GB available")
        }
    }

    // MARK: Several items (PANE-076)

    @Test func multipleItemsShowCountSizeRangeAndCommonValues() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFile(fixture.home + "/Documents/a.txt", size: 1_024, modified: Date(timeIntervalSinceReferenceDate: 800_000_000), tags: [FinderTag(name: "Red", color: .red)])
        fixture.fileSystem.addFile(fixture.home + "/Documents/b.txt", size: 2_048, modified: Date(timeIntervalSinceReferenceDate: 800_100_000))
        fixture.fileSystem.addFile(fixture.home + "/Documents/c.txt", size: 1_024, modified: Date(timeIntervalSinceReferenceDate: 800_200_000))
        let (window, model) = try await model(fixture)
        try await fixture.waitUntilLoaded(window.activeTab)
        try await show(["a.txt", "b.txt", "c.txt"], in: window, model: model, fixture: fixture)
        let content = model.content
        #expect(content.mode == .multiple)
        #expect(LocalizationOverride.withLanguage("en") { model.rebuild(); return model.content.header.title } == "3 items selected")
        #expect(LocalizationOverride.withLanguage("de") { model.rebuild(); return model.content.header.title } == "3 Objekte ausgewählt")
        #expect(content.row(for: .size)?.valueText == SizeFormatter(units: .binary, locale: LocalizationOverride.formattingLocale).string(fromByteCount: 4_096))
        #expect(content.row(for: .dateModified)?.valueText.contains("–") == true)
        #expect(content.row(for: .tags)?.value == .multipleValues)
        #expect(content.header.items.count == 3)
    }

    @Test func editsOfSeveralFilesAreOneJob() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fakes.runner.setAutoOutcome { _ in .init() }
        let (window, model) = try await model(fixture, files: ["a.txt", "b.txt", "c.txt"])
        try await fixture.waitUntilLoaded(window.activeTab)
        try await show(["a.txt", "b.txt", "c.txt"], in: window, model: model, fixture: fixture)
        model.setText("Red", for: .tags)
        #expect(model.hasChanges)
        #expect(model.content.row(for: .tags)?.value == .tags([FinderTag(name: "Red", color: .none)]))
        model.save()
        await model.waitForSave()
        #expect(!model.hasChanges)
        let writes = fixture.fakes.jobs.intents.compactMap { intent -> [URL]? in
            if case .writeProperties(let targets, _) = intent { return targets }
            return nil
        }
        #expect(writes.count == 1)
        #expect(writes.first?.map(\.lastPathComponent).sorted() == ["a.txt", "b.txt", "c.txt"])
        model.setText("x", for: .comments)
        model.cancelEdits()
        #expect(!model.hasChanges)
    }

    @Test func editsBecomePropertyChanges() {
        let targets = [URL(filePath: "/tmp/a.pdf")]
        let intent = DetailsPaneModel.intent(targets: targets, edits: [
            .comments: .text("Checked"), .rating: .rating(4), .tags: .tags([FinderTag(name: "Blue", color: .blue)]), .authors: .text("Ann; Ben"),
        ])
        guard case .writeProperties(let writtenTargets, let changes)? = intent else {
            Issue.record("a property-writer job")
            return
        }
        #expect(writtenTargets == targets)
        #expect(changes == [.authors(["Ann", "Ben"]), .finderComment("Checked"), .rating(4), .tags([FinderTag(name: "Blue", color: .blue)])])
        #expect(DetailsPaneModel.intent(targets: targets, edits: [:]) == nil)
    }

    @Test func imagesAndPDFsOfferDocumentMetadataButNotOtherFiles() {
        let pdf = FileItem(url: URL(filePath: "/tmp/a.pdf"), kind: .file, typeDescription: "PDF", size: 1)
        let text = FileItem(url: URL(filePath: "/tmp/a.txt"), kind: .file, typeDescription: "Text", size: 1)
        #expect(DetailsPaneEditing.isEditable(.title, item: pdf, isReadOnlyVolume: false))
        #expect(!DetailsPaneEditing.isEditable(.title, item: text, isReadOnlyVolume: false))
        #expect(DetailsPaneEditing.isEditable(.tags, item: text, isReadOnlyVolume: false))
        #expect(!DetailsPaneEditing.isEditable(.tags, item: text, isReadOnlyVolume: true))
        let edit = DetailsPaneEditing.edit(for: .tags, text: "red, Work", knownTags: [FinderTag(name: "Red", color: .red)])
        #expect(edit == .tags([FinderTag(name: "Red", color: .red), FinderTag(name: "Work", color: .none)]))
    }

    // MARK: Sections (PANE-072, PANE-073, DEV-124)

    @Test func activityShowsTheDownload() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, model) = try await model(fixture, files: ["setup.pdf"])
        fixture.fakes.metadata.setValues([.whereFrom: .strings(["https://example.com/setup.pdf"]), .dateDownloaded: .date(Date(timeIntervalSinceReferenceDate: 800_000_000))],
                                         for: fixture.home + "/Documents/setup.pdf")
        try await show(["setup.pdf"], in: window, model: model, fixture: fixture)
        let activity = try #require(model.content.section(DetailsPaneSection.activity.rawValue))
        #expect(LocalizationOverride.withLanguage("en") { model.rebuild(); return model.content.section(DetailsPaneSection.activity.rawValue)?.rows.first?.valueText }?
            .hasPrefix("Downloaded from example.com on") == true)
        #expect(!activity.rows.isEmpty)
    }

    @Test func relatedFilesShareTheBaseName() async throws {
        let fixture = try await ChromeFixture.make()
        let (window, model) = try await model(fixture, files: ["IMG_1234.HEIC", "IMG_1234.MOV", "other.txt"])
        try await fixture.waitUntilLoaded(window.activeTab)
        try await show(["IMG_1234.HEIC"], in: window, model: model, fixture: fixture)
        #expect(model.content.related.map(\.title) == ["IMG_1234.MOV"])
        let related = try #require(model.content.related.first)
        model.select(related)
        #expect(window.activeTab?.selection.selectedItems.map(\.name) == ["IMG_1234.MOV"])
    }

    @Test func gitSectionShowsBranchAndChanges() async throws {
        let fixture = try await ChromeFixture.make()
        let git = FakeGitSummaries()
        git.summary = GitSummary(branch: "main", upstream: "origin/main", ahead: 2, behind: 1, index: .init(added: 1, modified: 3),
                                 workingTree: .init(added: 2, modified: 5, deleted: 1), lastCommitMessage: "Fix", lastCommitAuthor: "alex")
        fixture.dependencies.gitSummaries = git
        let (window, model) = try await model(fixture)
        try await fixture.waitUntilLoaded(window.activeTab)
        model.refreshNow()
        await model.waitForLoads()
        model.rebuild()
        let section = try #require(model.content.section(DetailsPaneSection.git.rawValue))
        #expect(section.rows.map(\.valueText).contains("main"))
        #expect(section.rows.contains { $0.valueText == "+2 ~5 −1" })
        #expect(section.rows.contains { $0.valueText.contains("↑2 ↓1") })
    }

    // MARK: Hosting

    @Test func thePaneHostsSwiftUIAndTakesFocus() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.installPaneHandlers()
        let window = try await fixture.openWindow(at: "Documents")
        let controller = DetailsPaneViewController(windowModel: window, dependencies: fixture.dependencies)
        let hostWindow = fixture.host(controller.view, size: NSSize(width: 300, height: 600))
        controller.setActive(true)
        #expect(controller.model.isFollowing)
        #expect(controller.focusContent())
        #expect(hostWindow.firstResponder === controller.view)
        controller.setActive(false)
        #expect(!controller.model.isFollowing)
    }
}
