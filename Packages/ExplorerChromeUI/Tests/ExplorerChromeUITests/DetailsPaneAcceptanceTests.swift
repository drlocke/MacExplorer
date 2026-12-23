import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerChromeUI

/// Acceptance criteria of the details pane: the header actions (PANE-070), the per-family
/// property lists (PANE-071), Open Original Email (PANE-073), the sharing line (PANE-074), the
/// editable fields (PANE-075), volumes (PANE-078), Trash items and network hosts (PANE-079) and
/// the pane's accessibility elements (A11Y-G016).
@MainActor
@Suite(.serialized, .limitedConcurrency, .timeLimit(.minutes(2))) struct DetailsPaneAcceptanceTests {
    private func makeModel(_ fixture: ChromeFixture, at location: Location? = nil) async throws -> (WindowModel, DetailsPaneModel) {
        fixture.installPaneHandlers()
        fixture.folders(["Documents"])
        let window = try await fixture.openWindow(at: location ?? fixture.location("Documents"))
        let model = DetailsPaneModel(windowModel: window, dependencies: fixture.dependencies)
        model.setActive(true)
        return (window, model)
    }

    private func show(_ names: [String], in window: WindowModel, model: DetailsPaneModel, fixture: ChromeFixture) async throws {
        try await fixture.waitUntilLoaded(window.activeTab)
        try await eventuallyOnMain("the items are listed") {
            let listed = window.activeTab?.contents.snapshot.visibleIDs.compactMap { window.activeTab?.contents.item(withID: $0)?.name } ?? []
            return names.allSatisfy(listed.contains)
        }
        try fixture.select(names, in: window.activeTab)
        model.refreshNow()
        await model.waitForLoads()
        model.rebuild()
    }

    /// A value of a property's type (PANE-071 fixtures fill every property of their family).
    private static func sample(for key: PropertyKey) -> PropertyValue? {
        guard let descriptor = PropertyCatalog.descriptor(for: key) else { return nil }
        switch descriptor.valueType {
        case .string, .version: return .string("Sample \(key.rawValue)")
        case .path: return .string("/Users/alex/Sample")
        case .number: return .number(42)
        case .size: return .size(2_048)
        case .date: return .date(Date(timeIntervalSinceReferenceDate: 780_000_000))
        case .duration: return .duration(125)
        case .rating: return .rating(3)
        case .enumeration(let id): return PropertyEnumeration.enumeration(id).values.first.map { .string($0.id) }
        case .list: return .strings(["Ann", "Ben"])
        case .bool: return .bool(true)
        case .dimensions: return .dimensions(width: 640, height: 480)
        }
    }

    // MARK: PANE-070 · Share, Properties and renaming from the header

    @Test func shareAnchorsToTheButtonPropertiesOpensTheItemAndDoubleClickRenames() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["image.png"])
        let (window, model) = try await makeModel(fixture)
        var shareAnchors: [CGRect?] = []
        var propertiesItems: [[String]] = []
        fixture.app.commands.register(BlockCommandHandler([.shareShare, .fileProperties], perform: { command, context in
            if command == .shareShare { shareAnchors.append(context.anchorRect) }
            if command == .fileProperties { propertiesItems.append(context.items.map(\.name)) }
            return .performed
        }))
        try await show(["image.png"], in: window, model: model, fixture: fixture)
        #expect(model.content.actions.map(\.command) == [.fileOpen, .shareShare, .fileQuickLook, .fileProperties])
        let button = CGRect(x: 40, y: 300, width: 60, height: 24)
        model.perform(.shareShare, anchorRect: button)
        try await eventuallyOnMain("Share runs anchored to its button") { shareAnchors == [button] }
        model.perform(.fileProperties)
        try await eventuallyOnMain("Properties opens the selected item") { propertiesItems == [["image.png"]] }
        // A double-click on the name renames the item.
        #expect(model.content.header.canRename)
        model.beginRename()
        try await eventuallyOnMain("rename starts") { fixture.log.last(.fileRename) != nil }
        #expect(fixture.log.last(.fileRename)?.surface == .pane)
    }

    @Test func itemsOnReadOnlyVolumesCannotBeRenamedFromTheHeader() async throws {
        let fixture = try await ChromeFixture.make()
        let volume = FakeVolumeEvents.volume(name: "Image", mountPoint: fixture.root, uuid: "RO", kind: .diskImage, isReadOnly: true)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [volume])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        fixture.files(["locked.txt"])
        let (window, model) = try await makeModel(fixture)
        try await show(["locked.txt"], in: window, model: model, fixture: fixture)
        #expect(!model.content.header.canRename)
        model.beginRename()
        await fixture.settle()
        #expect(fixture.log.last(.fileRename) == nil)
        // Read-only volumes make every field read-only (PANE-075).
        #expect(model.content.rows.allSatisfy { !$0.isEditable })
    }

    // MARK: PANE-071 · The properties of each family

    /// A fixture item of a family with a value for every property of the family's list.
    private func fixtureItem(_ fixture: ChromeFixture, family: PropertyCatalog.ItemFamily) -> FileItem {
        let folder = fixture.home + "/Documents/"
        let date = Date(timeIntervalSinceReferenceDate: 790_000_000)
        func file(_ name: String, kind: ItemKind = .file, type: UTType?, description: String) -> FileItem {
            FileItem(url: URL(filePath: folder + name, directoryHint: kind == .folder ? .isDirectory : .notDirectory), kind: kind, contentType: type,
                     typeDescription: description, size: 4_096, allocatedSize: 4_096, dateCreated: date, dateModified: date)
        }
        var item: FileItem = switch family {
        case .image: file("photo.jpg", type: .jpeg, description: "JPEG image")
        case .audio: file("song.m4a", type: .mpeg4Audio, description: "MPEG-4 audio")
        case .pdf: file("report.pdf", type: .pdf, description: "PDF document")
        case .officeDocument: file("letter.docx", type: UTType("org.openxmlformats.wordprocessingml.document"), description: "Word document")
        case .folder: file("Projects", kind: .folder, type: .folder, description: "Folder")
        case .application: file("Tool.app", kind: .package, type: .applicationBundle, description: "Application")
        case .link: file("Shortcut alias", kind: .alias, type: .aliasFile, description: "Alias")
        default: file("other.bin", type: .data, description: "Document")
        }
        if family == .link { item.linkTarget = URL(filePath: folder + "Target.txt") }
        let properties = PropertyCatalog.properties(for: family)
        for group in properties.detailsPane where group.section != .header && group.section != .sharing {
            for key in group.keys where item.propertyValue(for: key).isNone {
                if let value = Self.sample(for: key) { item.extra[key] = value }
            }
        }
        return item
    }

    @Test(arguments: [PropertyCatalog.ItemFamily.image, .audio, .pdf, .officeDocument, .folder, .application, .link])
    func eachFamilyShowsExactlyItsPropertiesInSectionOrder(_ family: PropertyCatalog.ItemFamily) async throws {
        let fixture = try await ChromeFixture.make()
        let sizes = FakeFolderSizes()
        fixture.dependencies.folderSizes = sizes
        let git = FakeGitSummaries()
        git.summary = GitSummary(branch: "main")
        fixture.dependencies.gitSummaries = git
        let item = fixtureItem(fixture, family: family)
        fixture.fileSystem.add(item)
        let (window, model) = try await makeModel(fixture)
        #expect(PropertyCatalog.itemFamily(for: item, in: window.activeTab?.location) == family)
        try await show([item.name], in: window, model: model, fixture: fixture)
        let expected = PropertyCatalog.properties(for: family).detailsPane.filter { $0.section != .header && $0.section != .sharing }
        let content = model.content
        // The Activity section (PANE-072: "You opened this …") follows the property sections.
        let propertySections = content.sections.map(\.id).filter { $0 != DetailsPaneSection.activity.rawValue }
        #expect(propertySections == expected.map(\.section.rawValue), "the sections in the family's order")
        for group in expected {
            let section = try #require(content.section(group.section.rawValue))
            #expect(section.rows.compactMap(\.key) == group.keys, "exactly the listed properties of \(group.section)")
        }
    }

    @Test func emptyNonEditableValuesAreLeftOut() async throws {
        let fixture = try await ChromeFixture.make()
        let date = Date(timeIntervalSinceReferenceDate: 790_000_000)
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Documents/bare.pdf"), kind: .file, contentType: .pdf,
                                        typeDescription: "PDF document", size: 1_024, dateCreated: date, dateModified: date))
        let (window, model) = try await makeModel(fixture)
        try await show(["bare.pdf"], in: window, model: model, fixture: fixture)
        let keys = model.content.rows.compactMap(\.key)
        for key in [PropertyKey.pages, .programName, .contentCreated, .whereFrom] { #expect(!keys.contains(key), "no value, not editable: \(key)") }
        for key in [PropertyKey.title, .subject, .authors, .tags, .comments] { #expect(keys.contains(key), "editable: \(key) stays with its placeholder") }
        let family = PropertyCatalog.properties(for: .pdf).detailsPaneKeys
        #expect(keys == family.filter { keys.contains($0) && $0 != .name }.reduce(into: [PropertyKey]()) { if !$0.contains($1) { $0.append($1) } },
                "the remaining rows keep the family order")
    }

    // MARK: PANE-073 · Open Original Email

    @Test func aMailAttachmentOffersItsOriginalEmail() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["invoice.pdf", "download.pdf"])
        let (window, model) = try await makeModel(fixture)
        fixture.fakes.metadata.setValues([.whereFrom: .strings(["message:%3C1234@example.com%3E", "anna@example.com"])],
                                         for: fixture.home + "/Documents/invoice.pdf")
        fixture.fakes.metadata.setValues([.whereFrom: .strings(["https://example.com/download.pdf"])], for: fixture.home + "/Documents/download.pdf")
        try await show(["invoice.pdf"], in: window, model: model, fixture: fixture)
        let email = try #require(model.content.originalEmail)
        #expect(email.scheme == "message")
        #expect(LocalizationOverride.withLanguage("en") { loc("detailsPane.related.originalEmail") } == "Open Original Email")
        model.openOriginalEmail()
        try await eventuallyOnMain("the email opens") { fixture.fakes.applications.opened.contains { $0.scheme == "message" } }
        try await show(["download.pdf"], in: window, model: model, fixture: fixture)
        #expect(model.content.originalEmail == nil, "a web download has no email")
    }

    // MARK: PANE-074 · The sharing line

    @Test func aFolderSharedOverSMBNamesItsShare() async throws {
        let fixture = try await ChromeFixture.make()
        let sharing = FakeNetworkSharing()
        sharing.folders = [NetworkSharedFolder(path: fixture.home + "/Documents/Projects/", name: "Team Projects")]
        fixture.dependencies.networkSharing = sharing
        fixture.folders(["Documents/Projects", "Documents/Private"])
        let (window, model) = try await makeModel(fixture)
        try await show(["Projects"], in: window, model: model, fixture: fixture)
        #expect(LocalizationOverride.withLanguage("en") { model.rebuild(); return model.content.sharingStatus } == "Shared on the network as “Team Projects”")
        #expect(LocalizationOverride.withLanguage("de") { model.rebuild(); return model.content.sharingStatus } == "Im Netzwerk als „Team Projects“ freigegeben")
        try await show(["Private"], in: window, model: model, fixture: fixture)
        #expect(LocalizationOverride.withLanguage("en") { model.rebuild(); return model.content.sharingStatus } == "Not shared")
        #expect(LocalizationOverride.withLanguage("de") { model.rebuild(); return model.content.sharingStatus } == "Nicht geteilt")
    }

    /// DEV-213: a cloud-only file says in plain words where it is and what opening does.
    @Test func cloudOnlyItemsSayWhatThatMeans() async throws {
        let fixture = try await ChromeFixture.make()
        let root = fixture.home + "/Documents"
        fixture.files(["local.txt"])
        var file = fixture.fakes.fileSystem.addFile(root + "/online.txt")
        file.cloudStatus = .cloudOnly
        fixture.fakes.fileSystem.add(file)
        fixture.fakes.cloudRoots.set(roots: [.init(path: root, name: "OneDrive – Personal")], iCloudDrive: nil)
        fixture.app.refreshCloudRoots()
        try await eventuallyOnMain("cloud roots load") { !fixture.app.cloudRoots.isEmpty }
        let (window, model) = try await makeModel(fixture)
        try await show(["online.txt"], in: window, model: model, fixture: fixture)
        #expect(LocalizationOverride.withLanguage("en") { model.rebuild(); return model.content.cloudNote }
            == "Only in OneDrive – Personal. Takes up no space on this Mac. Opening it downloads it.")
        #expect(LocalizationOverride.withLanguage("de") { model.rebuild(); return model.content.cloudNote }
            == "Nur in OneDrive – Personal. Belegt keinen Speicherplatz auf diesem Mac. Beim Öffnen wird die Datei geladen.")
        try await show(["local.txt"], in: window, model: model, fixture: fixture)
        #expect(model.content.cloudNote == nil)
    }

    @Test func sharedCloudItemsShowTheOwnerAndThePermission() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["plan.pages", "budget.numbers", "mine.key"])
        var owner = PersonNameComponents()
        owner.givenName = "Anna"
        owner.familyName = "Berg"
        fixture.fakes.cloud.setSharing(.init(role: .participant, permissions: .readWrite, owner: owner), for: fixture.home + "/Documents/plan.pages")
        fixture.fakes.cloud.setSharing(.init(role: .participant, permissions: .readOnly, owner: owner), for: fixture.home + "/Documents/budget.numbers")
        fixture.fakes.cloud.setSharing(.init(role: .owner, permissions: .readWrite), for: fixture.home + "/Documents/mine.key")
        let (window, model) = try await makeModel(fixture)
        func line(_ name: String, _ language: String) async throws -> String? {
            try await withLanguage(language) {
                // A new selection loads the sharing facts again (in this language).
                try fixture.select([], in: window.activeTab)
                model.refreshNow()
                try await show([name], in: window, model: model, fixture: fixture)
                return model.content.sharingStatus
            }
        }
        #expect(try await line("plan.pages", "en") == "Shared by Anna Berg · You can make changes")
        #expect(try await line("plan.pages", "de") == "Geteilt von Anna Berg · Du kannst Änderungen vornehmen")
        #expect(try await line("budget.numbers", "en") == "Shared by Anna Berg · View only")
        // DEV-070 owns the permission words; its German read-only word („Nur anzeigen“, the
        // macOS wording of PANE-074's open question 16) differs from CHECK's „Nur Lesen“.
        let readOnlyGerman = try #require(try await line("budget.numbers", "de"))
        #expect(readOnlyGerman.hasPrefix("Geteilt von Anna Berg · "))
        #expect(readOnlyGerman != "Geteilt von Anna Berg · Du kannst Änderungen vornehmen")
        #expect(try await line("mine.key", "en") == "Shared by you")
    }

    // MARK: PANE-075 · Editable fields

    @Test func imagesEditTheirDateTakenAndPositionAndAudioItsTags() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fakes.runner.setAutoOutcome { _ in .init() }
        let date = Date(timeIntervalSinceReferenceDate: 790_000_000)
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Documents/photo.jpg"), kind: .file, contentType: .jpeg, typeDescription: "JPEG image",
                                        size: 1_024, dateCreated: date, dateModified: date,
                                        extra: [.latitude: .number(48.137), .longitude: .number(11.575)]))
        fixture.fileSystem.add(FileItem(url: URL(filePath: fixture.home + "/Documents/song.m4a"), kind: .file, contentType: .mpeg4Audio,
                                        typeDescription: "MPEG-4 audio", size: 1_024, dateCreated: date, dateModified: date))
        fixture.files(["notes.txt"])
        let (window, model) = try await makeModel(fixture)
        try await show(["photo.jpg"], in: window, model: model, fixture: fixture)
        for key in [PropertyKey.dateTaken, .latitude, .longitude, .title, .rating] {
            #expect(model.content.row(for: key)?.isEditable == true, "\(key) is editable for images")
        }
        // A new latitude keeps the longitude: one position change.
        await withLanguage("en") {
            model.setText("52.52", for: .latitude)
            model.setText("2026-09-25 14:03", for: .dateTaken)
            model.save()
            await model.waitForSave()
        }
        #expect(fixture.fakes.jobs.intents.contains { intent in
            guard case .writeProperties(let targets, let changes) = intent, targets.map(\.lastPathComponent) == ["photo.jpg"] else { return false }
            return changes.contains(.location(.init(latitude: 52.52, longitude: 11.575)))
        }, "a new latitude keeps the longitude")
        #expect(fixture.fakes.jobs.intents.contains { intent in
            guard case .writeProperties(let targets, let changes) = intent, targets.map(\.lastPathComponent) == ["photo.jpg"] else { return false }
            return changes.contains { change in
                if case .dateTaken(let value?) = change { return value > date }
                return false
            }
        }, "the typed date taken")
        // An invalid value is not saved and says why.
        model.setText("north", for: .latitude)
        let jobs = fixture.fakes.jobs.intents.count
        model.save()
        #expect(model.saveError != nil)
        #expect(model.hasChanges)
        #expect(fixture.fakes.jobs.intents.count == jobs)
        model.cancelEdits()
        // The M4A audio fields are editable too; plain text files offer none of them.
        try await show(["song.m4a"], in: window, model: model, fixture: fixture)
        for key in [PropertyKey.title, .artist, .album, .albumArtist, .year, .genre, .track] {
            #expect(model.content.row(for: key)?.isEditable == true, "\(key) is editable for M4A")
        }
        model.setText("Blue Album", for: .album)
        model.setText("2024", for: .year)
        model.save()
        await model.waitForSave()
        #expect(fixture.fakes.jobs.intents.contains { intent in
            guard case .writeProperties(let targets, let changes) = intent, targets.map(\.lastPathComponent) == ["song.m4a"] else { return false }
            return changes.contains(.album("Blue Album")) && changes.contains(.year(2024))
        }, "the album and the year")
        try await show(["notes.txt"], in: window, model: model, fixture: fixture)
        #expect(model.content.row(for: .dateTaken) == nil)
        #expect(model.content.row(for: .album) == nil)
    }

    @Test func saveAndCancelAndUndoAfterSaving() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.files(["report.pdf"])
        let state = UndoRecord.ItemState(path: fixture.home + "/Documents/report.pdf", size: 1_024)
        let record = UndoRecord(kind: .writeProperties, items: [.init(before: .path(state), after: .path(state),
                                                                     metadataBefore: ["comment": .string("")], metadataAfter: ["comment": .string("Checked")])],
                                date: Date(timeIntervalSinceReferenceDate: 790_000_000))
        fixture.fakes.runner.setAutoOutcome { _ in .init(undo: record) }
        let (window, model) = try await makeModel(fixture)
        try await show(["report.pdf"], in: window, model: model, fixture: fixture)
        // ⎋ (Cancel) reverts the typed value.
        model.setText("Draft", for: .comments)
        #expect(model.hasChanges)
        #expect(model.content.row(for: .comments)?.value == .text("Draft"))
        model.cancelEdits()
        #expect(!model.hasChanges)
        #expect(model.content.row(for: .comments)?.value == .text(""))
        // ↩ (Save) writes one job.
        model.setText("Checked", for: .comments)
        model.save()
        await model.waitForSave()
        #expect(!model.hasChanges)
        #expect(fixture.fakes.jobs.intents.contains { intent in
            if case .writeProperties(_, let changes) = intent { return changes == [.finderComment("Checked")] }
            return false
        })
        // ⌘Z runs the job's inverse, which restores the previous value in the file.
        try await eventuallyOnMain("the save is undoable") { fixture.app.undo.canUndo }
        _ = await fixture.app.undo.undo()
        try await eventuallyOnMain("⌘Z builds the inverse job") { fixture.fakes.undo.builtJobs.contains { $0.record.id == record.id } }
    }

    // MARK: PANE-078 · Volumes

    @Test func aDiskImageVolumeShowsItsTypeFileSystemCapacityAndButtons() async throws {
        let fixture = try await ChromeFixture.make()
        fixture.fileSystem.addFolder(fixture.root + "/Volumes/Backup")
        var volume = FakeVolumeEvents.volume(name: "Backup", mountPoint: fixture.root + "/Volumes/Backup", uuid: "IMG", kind: .diskImage, fileSystemType: "apfs")
        volume.capacity = VolumeCapacity(total: 100 * 1_073_741_824, available: 40 * 1_073_741_824)
        fixture.fakes.volumes.send(.volumesChanged(.init(volumes: [volume])))
        try await eventuallyOnMain { fixture.app.volumes.volumes.count == 1 }
        let (window, model) = try await withLanguage("en") { try await makeModel(fixture, at: .thisMac) }
        try await withLanguage("en") {
            try await show(["Backup"], in: window, model: model, fixture: fixture)
        }
        let content = model.content
        #expect(content.mode == .volume)
        #expect(content.row(for: .type)?.valueText == "Disk Image")
        #expect(content.row(for: .fileSystem)?.valueText.isEmpty == false)
        guard case .capacity(let capacity)? = content.rows.first(where: { $0.id == "capacity" })?.value else {
            Issue.record("a capacity bar")
            return
        }
        let free = SizeFormatter(units: .binary, locale: Locale(identifier: "en")).string(fromByteCount: 40 * 1_073_741_824)
        #expect(LocalizationOverride.withLanguage("en") { capacity.text }.hasPrefix(free))
        #expect(LocalizationOverride.withLanguage("en") { capacity.text }.contains(" free of "))
        #expect(content.actions.map(\.command) == [.driveEject, .fileProperties])
        #expect(content.sharingStatus == nil)
    }

    // MARK: PANE-079 · Trash items and network hosts

    @Test func aTrashItemShowsWhereItCameFromAndRestoresIt() async throws {
        let fixture = try await ChromeFixture.make()
        let deleted = Date(timeIntervalSinceReferenceDate: 790_000_000)
        let trashed = FileItem(url: URL(filePath: fixture.root + "/.Trash/report.pdf"), kind: .file, contentType: .pdf, typeDescription: "PDF document",
                               size: 2_048, dateModified: deleted,
                               extra: [.originalLocation: .string(fixture.home + "/Documents"), .dateDeleted: .date(deleted)])
        fixture.serve(.trash, items: [trashed])
        var restored: [[String]] = []
        let (window, model) = try await makeModel(fixture, at: .trash)
        fixture.app.commands.register(BlockCommandHandler([.trashRestore], perform: { _, context in
            restored.append(context.items.map(\.name))
            return .performed
        }))
        try await show(["report.pdf"], in: window, model: model, fixture: fixture)
        let content = model.content
        #expect(content.section(DetailsPaneSection.trash.rawValue)?.rows.compactMap(\.key) == [.originalLocation, .dateDeleted, .size, .type])
        guard case .location(let text, let target)? = content.row(for: .originalLocation)?.value else {
            Issue.record("Original Location is a link")
            return
        }
        #expect(text == "~/Documents")
        #expect(target.folderURL?.lastPathComponent == "Documents")
        #expect(content.row(for: .dateDeleted)?.valueText.isEmpty == false)
        #expect(content.actions.map(\.command) == [.trashRestore, .fileProperties])
        model.perform(.trashRestore)
        try await eventuallyOnMain("Restore puts the item back") { restored == [["report.pdf"]] }
    }

    @Test func aNetworkHostShowsItsFactsAndConnect() async throws {
        let fixture = try await ChromeFixture.make()
        let host = FileItem(url: URL(string: "smb://nas.local")!, name: "nas", kind: .virtual, typeDescription: "Computer",
                            extra: [.networkCategory: .string("Computer"), .services: .strings(["SMB", "Screen Sharing"]), .ipAddress: .string("192.168.1.20")])
        fixture.serve(.network, items: [host])
        var connected: [[String]] = []
        let (window, model) = try await withLanguage("en") { try await makeModel(fixture, at: .network) }
        fixture.app.commands.register(BlockCommandHandler([.fileOpen], perform: { _, context in
            connected.append(context.items.map(\.name))
            return .performed
        }))
        try await withLanguage("en") { try await show(["nas"], in: window, model: model, fixture: fixture) }
        let content = model.content
        #expect(content.row(for: .networkCategory)?.valueText == "Computer")
        #expect(content.row(for: .services)?.valueText.contains("SMB") == true)
        #expect(content.row(for: .ipAddress)?.valueText == "192.168.1.20")
        #expect(content.actions.map(\.command) == [.fileOpen])
        #expect(LocalizationOverride.withLanguage("en") { model.rebuild(); return model.content.actions.first?.title } == "Connect")
        model.perform(.fileOpen)
        try await eventuallyOnMain("Connect opens the host") { connected == [["nas"]] }
    }

    // MARK: A11Y-G016 · Tags, rating and labelled values

    @Test func tagsAreOneElementEachAndTheRatingIsALabelledSlider() {
        LocalizationOverride.withLanguage("en") {
            #expect(DetailsRatingView.accessibilityLabel == "Rating")
            #expect(DetailsRatingView.accessibilityValue(3) == "3 stars")
            #expect(DetailsTagView.accessibilityLabel(of: FinderTag(name: "Work", color: .blue)) == "Work, tag")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(DetailsRatingView.accessibilityLabel == "Bewertung")
            #expect(DetailsRatingView.accessibilityValue(3) == "3 Sterne")
            #expect(DetailsTagView.accessibilityLabel(of: FinderTag(name: "Arbeit", color: .blue)) == "Arbeit, Tag")
        }
        #expect(DetailsRatingView.adjusted(3, increment: true) == 4)
        #expect(DetailsRatingView.adjusted(5, increment: true) == 5)
        #expect(DetailsRatingView.adjusted(0, increment: false) == 0)
        #expect(DetailsRatingView.adjusted(3, increment: false) == 2)
    }
}

/// A fixed list of SMB share points (`sharing -l`).
final class FakeNetworkSharing: NetworkSharingProviding {
    var folders: [NetworkSharedFolder] = []
    private(set) var reads = 0

    func sharedFolders() async -> [NetworkSharedFolder] {
        reads += 1
        return folders
    }
}
