import Foundation
import Testing
@testable import ExplorerCore

struct ViewSettingsResolverTests {
    typealias Resolver = ViewSettingsResolver
    typealias Key = ViewSettingsResolver.FolderKey
    typealias Records = ViewSettingsResolver.Records

    let date = Date(timeIntervalSince1970: 1_800_000_000)
    let home = Key(volume: "VOL", fileID: 1, path: "/Users/alex")
    let documents = Key(volume: "VOL", fileID: 10, path: "/Users/alex/Documents")
    let letters = Key(volume: "VOL", fileID: 11, path: "/Users/alex/Documents/Letters")
    let invoices = Key(volume: "VOL", fileID: 12, path: "/Users/alex/Documents/Invoices")
    let music = Key(volume: "VOL", fileID: 20, path: "/Users/alex/Music")

    private func context(_ key: Key, _ template: FolderTemplates.TemplateID = .documents, source: ViewSettings.FolderTypeSource = .detected,
                         volume: Resolver.VolumeClass = .localFast, cloud: Bool = false) -> Resolver.Context {
        Resolver.Context(key: key, detectedTemplate: template, detectedSource: source, isCloudFolder: cloud, volumeClass: volume)
    }

    private func resolve(_ context: Resolver.Context, _ records: Records, remember: Bool = true, vetoes: Resolver.Vetoes = .init()) throws -> Resolver.Resolution {
        try #require(Resolver.resolve(context, records: records, rememberFolderViews: remember, vetoes: vetoes))
    }

    /// Records a changed view for a folder (what `ViewSettingsStore` does after a change).
    private func change(_ records: inout Records, _ context: Resolver.Context, remember: Bool = true, limit: Int = 10_000,
                        _ edit: (inout ViewSettings) -> Void) throws {
        let resolution = try resolve(context, records, remember: remember)
        var settings = resolution.settings
        edit(&settings)
        records.record(settings, for: context, basePreset: resolution.basePreset, rememberFolderViews: remember, limit: limit, date: date)
    }

    private func tiles() throws -> ViewSettings.Preset {
        var preset = try #require(FolderTemplates.builtInPreset(for: .documents))
        preset.layout = .tiles
        return preset
    }

    // MARK: Resolution order (VIEWS-G253)

    @Test func builtInTemplateWithoutAnyRecord() throws {
        let resolution = try resolve(context(documents), Records())
        #expect(resolution.presetSource == .builtInTemplate)
        #expect(resolution.settings.template == .documents)
        #expect(resolution.settings.layout == .details)
        #expect(resolution.settings.preset == FolderTemplates.builtInPreset(for: .documents))
    }

    @Test func resolutionOrderTable() throws {
        var records = Records()
        let ctx = context(letters)
        // (5) built-in
        #expect(try resolve(ctx, records).presetSource == .builtInTemplate)
        // (4) user template default
        records.applyToFolders(of: .documents, preset: try tiles())
        #expect(try resolve(ctx, records).presetSource == .templateDefault)
        #expect(try resolve(ctx, records).settings.layout == .tiles)
        // (3) nearest subtree rule
        var listPreset = try tiles()
        listPreset.layout = .list
        records.applyToSubfolders(of: documents, preset: listPreset)
        #expect(try resolve(ctx, records).presetSource == .subtreeRule)
        #expect(try resolve(ctx, records).settings.layout == .list)
        // (2) the folder's own entry
        try change(&records, ctx) { $0.layout = .content }
        #expect(try resolve(ctx, records).presetSource == .folderEntry)
        #expect(try resolve(ctx, records).settings.layout == .content)
        // (1) the pinned entry
        try change(&records, ctx) { $0.pinned = true; $0.layout = .smallIcons }
        #expect(try resolve(ctx, records).presetSource == .pinnedEntry)
        #expect(try resolve(ctx, records).settings.layout == .smallIcons)
    }

    @Test func rememberFolderViewsOffIgnoresEntriesButKeepsRulesAndDefaults() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .content }
        records.applyToFolders(of: .documents, preset: try tiles())
        // Unpinned entries are neither read ...
        #expect(try resolve(context(letters), records, remember: false).presetSource == .templateDefault)
        // ... nor written.
        var fresh = Records()
        try change(&fresh, context(invoices), remember: false) { $0.layout = .list }
        #expect(fresh.folderCount == 0)
        fresh.recordVisit(for: context(invoices), detectedTemplate: .documents, source: .detected, rememberFolderViews: false, limit: 10, date: date)
        #expect(fresh.folderCount == 0)
        // A subtree rule still applies.
        var listPreset = try tiles()
        listPreset.layout = .list
        fresh.applyToSubfolders(of: documents, preset: listPreset)
        #expect(try resolve(context(invoices), fresh, remember: false).settings.layout == .list)
        // A pinned entry applies (explicit "Always open in this view").
        try change(&records, context(letters)) { $0.pinned = true }
        #expect(try resolve(context(letters), records, remember: false).presetSource == .pinnedEntry)
    }

    @Test func onlyDifferencesAreStored() throws {
        var records = Records()
        try change(&records, context(documents)) { _ in }
        let entry = try #require(records.entry(for: context(documents)))
        #expect(entry.patch.isEmpty)
        #expect(entry.template == .documents)
        try change(&records, context(documents)) { $0.sort = [ExplorerCore.SortDescriptor(key: .size, ascending: false)] }
        let changed = try #require(records.entry(for: context(documents)))
        #expect(changed.patch.sort == [ExplorerCore.SortDescriptor(key: .size, ascending: false)])
        #expect(changed.patch.layout == nil)
        #expect(changed.lastUsed == date)
    }

    // MARK: Vetoes (VIEWS-G243, VIEW-100, VIEWS-G273)

    @Test func alwaysShowIconsVetoesThumbnailsEverywhere() throws {
        var records = Records()
        try change(&records, context(music, .pictures)) { $0.showIconPreview = true }
        let normal = try resolve(context(music, .pictures), records)
        #expect(normal.showsThumbnails)
        #expect(normal.showsFolderContentPreviews)
        let vetoed = try resolve(context(music, .pictures), records, vetoes: .init(alwaysShowIcons: true))
        #expect(!vetoed.showsThumbnails)
        #expect(vetoed.iconPreviewVetoed)
        #expect(!vetoed.showsFolderContentPreviews)
    }

    @Test func showIconPreviewIsPerFolder() throws {
        var records = Records()
        try change(&records, context(music, .pictures)) { $0.showIconPreview = false }
        #expect(try !resolve(context(music, .pictures), records).showsThumbnails)
        #expect(try resolve(context(documents, .pictures), records).showsThumbnails)
    }

    static let thumbnailLayouts: [(ViewLayout, Double, Int, Bool)] = [
        (.extraLargeIcons, 256, 16, true), (.largeIcons, 96, 16, true), (.mediumIcons, 48, 16, true),
        (.smallIcons, 16, 16, false), (.list, 16, 16, false), (.details, 16, 16, false), (.details, 16, 32, true),
        (.tiles, 48, 16, true), (.content, 48, 16, true),
    ]

    @Test(arguments: thumbnailLayouts)
    func layoutsThatShowThumbnails(layout: ViewLayout, size: Double, detailsIcon: Int, shows: Bool) throws {
        var records = Records()
        try change(&records, context(documents)) {
            $0.layout = layout
            $0.iconSize = size
            $0.detailsIconSize = detailsIcon
        }
        #expect(try resolve(context(documents), records).showsThumbnails == shows)
    }

    @Test func networkPolicy() throws {
        let records = Records()
        let network = context(documents, .pictures, volume: .network)
        let defaults = try resolve(network, records)
        #expect(defaults.showsThumbnails, "view.network.thumbnails defaults to on")
        #expect(!defaults.showsFolderContentPreviews)
        #expect(!defaults.showsCustomIcons)
        #expect(defaults.readsContentsForColumns)
        #expect(defaults.calculatingFolderSizesNeedsConfirmation)
        let off = try resolve(network, records, vetoes: .init(networkThumbnails: false, networkFolderPreviews: true, networkCustomIcons: true, networkReadContentsForColumns: false))
        #expect(!off.showsThumbnails)
        #expect(off.showsFolderContentPreviews)
        #expect(off.showsCustomIcons)
        #expect(!off.readsContentsForColumns)
        let slow = try resolve(context(documents, .pictures, volume: .localSlow), records)
        #expect(!slow.showsFolderContentPreviews)
        #expect(!slow.calculatingFolderSizesNeedsConfirmation)
        #expect(try resolve(context(documents, .pictures, volume: .cloud), records).showsCustomIcons)
    }

    @Test func calculateFolderSizesFollowsTheGlobalSettingUnlessSet() throws {
        var records = Records()
        #expect(try !resolve(context(documents), records).calculatesFolderSizes)
        #expect(try resolve(context(documents), records, vetoes: .init(calculateFolderSizesDefault: true)).calculatesFolderSizes)
        try change(&records, context(documents)) { $0.calculateFolderSizes = false }
        #expect(try !resolve(context(documents), records, vetoes: .init(calculateFolderSizesDefault: true)).calculatesFolderSizes)
    }

    @Test func folderItemCountsFollowShowItemInfoAndTheNetworkPolicy() throws {
        var records = Records()
        try change(&records, context(documents)) { $0.showItemInfo = true }
        #expect(try resolve(context(documents), records).countsFolderItems)
        let networkKey = Key(path: "/Volumes/share/docs")
        try change(&records, context(networkKey, volume: .network)) { $0.showItemInfo = true }
        #expect(try !resolve(context(networkKey, volume: .network), records).countsFolderItems)
        #expect(try resolve(context(networkKey, volume: .network), records, vetoes: .init(networkCountFolderItems: true)).countsFolderItems)
    }

    @Test func vetoesFromSettings() {
        var settings = AppSettings()
        settings.view.alwaysShowIcons = true
        settings.view.networkThumbnails = false
        settings.view.calculateFolderSizes = true
        let vetoes = Resolver.Vetoes(settings: settings)
        #expect(vetoes.alwaysShowIcons && !vetoes.networkThumbnails && vetoes.calculateFolderSizesDefault)
        #expect(vetoes.folderContentPreviews && !vetoes.networkFolderPreviews && vetoes.networkReadContentsForColumns)
    }

    // MARK: Folder types (VIEW-073, B.4.4)

    @Test func optimizeForSwitchesTheTemplateAndStoresOneSubtreeRule() throws {
        var records = Records()
        try change(&records, context(documents)) { $0.layout = .tiles }
        records.optimizeFolder(context(documents), for: .music, alsoSubfolders: true, limit: 100, date: date)
        let folder = try resolve(context(documents), records)
        #expect(folder.settings.template == .music)
        #expect(folder.settings.folderTypeSource == .user)
        #expect(folder.settings.preset == FolderTemplates.builtInPreset(for: .music), "preset reset to the new template")
        #expect(records.subtreeRules.count == 1)
        // A newly created subfolder (no entry, detected as General items) opens with Music.
        let newSubfolder = context(Key(volume: "VOL", fileID: 99, path: "/Users/alex/Documents/New"), .generalItems)
        let sub = try resolve(newSubfolder, records)
        #expect(sub.settings.template == .music)
        #expect(sub.settings.folderTypeSource == .subtreeRule)
        // Detection never overwrites a user choice.
        #expect(try resolve(context(documents, .pictures), records).settings.template == .music)
        // A second optimize with subfolders replaces the rule instead of adding one.
        records.optimizeFolder(context(documents), for: .videos, alsoSubfolders: true, limit: 100, date: date)
        #expect(records.subtreeRules.count == 1)
        #expect(try resolve(newSubfolder, records).settings.template == .videos)
    }

    @Test func pinnedFolderKeepsItsPresetWhenItsTypeChanges() throws {
        var records = Records()
        try change(&records, context(documents)) { $0.layout = .content; $0.pinned = true }
        records.optimizeFolder(context(documents), for: .pictures, alsoSubfolders: false, limit: 100, date: date)
        let resolution = try resolve(context(documents), records)
        #expect(resolution.settings.template == .pictures)
        #expect(resolution.settings.layout == .content)
        #expect(resolution.presetSource == .pinnedEntry)
    }

    @Test func detectedTypeIsStoredAndNotReevaluated() throws {
        var records = Records()
        records.recordVisit(for: context(music, .music), detectedTemplate: .music, source: .detected, rememberFolderViews: true, limit: 100, date: date)
        #expect(try resolve(context(music, .pictures), records).settings.template == .music)
        // Undetermined folders are detected again on the next visit.
        let empty = Key(volume: "VOL", fileID: 30, path: "/Users/alex/Empty")
        records.recordVisit(for: context(empty, .generalItems, source: .undetermined), detectedTemplate: .generalItems, source: .undetermined, rememberFolderViews: true, limit: 100, date: date)
        #expect(try resolve(context(empty, .pictures), records).settings.template == .pictures)
        records.recordVisit(for: context(empty, .pictures), detectedTemplate: .pictures, source: .detected, rememberFolderViews: true, limit: 100, date: date)
        #expect(records.entry(for: context(empty))?.template == .pictures)
        #expect(records.entry(for: context(empty))?.folderTypeSource == .detected)
    }

    // MARK: Folder pictures (PANE-139)

    /// The picture of Properties ▸ Customize is stored and shown whatever
    /// `view.rememberFolderViews` says, without storing any view field, and Restore Default
    /// removes only the picture.
    @Test func folderPicturesAreWrittenAndReadEvenWhileFolderViewsAreNotRemembered() throws {
        var records = Records()
        let picture = StoredBookmark(path: "/Users/alex/Pictures/Cover.png")
        // Remembering is off: a view change is dropped, the picture is not.
        try change(&records, context(documents), remember: false) { $0.layout = .tiles }
        #expect(records.entry(for: context(documents)) == nil)
        let snapshot = records.setFolderPicture(picture, for: context(documents), limit: 100, date: date)
        #expect(!snapshot.isEmpty)
        let stored = try #require(records.entry(for: context(documents)))
        #expect(stored.folderPicture == picture)
        #expect(stored.patch.isEmpty, "no preset field is stored")
        #expect(stored.template == .documents && stored.folderTypeSource == .detected, "the detected type, as a visit stores it")
        #expect(!stored.pinned)
        #expect(try resolve(context(documents), records, remember: false).settings.folderPicture == picture)
        #expect(try resolve(context(documents), records, remember: false).settings.layout != .tiles)
        #expect(try resolve(context(documents), records, remember: true).settings.folderPicture == picture)
        // Setting the same picture again changes nothing.
        #expect(records.setFolderPicture(picture, for: context(documents), limit: 100, date: date).isEmpty)
        // Undo returns to "no entry".
        records.restore(snapshot)
        #expect(records.entry(for: context(documents)) == nil)
    }

    @Test func restoreDefaultRemovesOnlyThePicture() throws {
        var records = Records()
        let picture = StoredBookmark(path: "/Users/alex/Pictures/Cover.png")
        try change(&records, context(documents)) { $0.layout = .tiles; $0.collapsedGroups = ["A"] }
        records.setFolderPicture(picture, for: context(documents), limit: 100, date: date)
        let withPicture = try resolve(context(documents), records)
        #expect(withPicture.settings.folderPicture == picture)
        #expect(withPicture.settings.layout == .tiles, "the view fields stay")
        // A later view change keeps the picture (it is part of the resolved settings).
        try change(&records, context(documents)) { $0.layout = .list }
        #expect(try resolve(context(documents), records).settings.folderPicture == picture)
        let removal = records.setFolderPicture(nil, for: context(documents), limit: 100, date: date)
        #expect(!removal.isEmpty)
        let after = try resolve(context(documents), records)
        #expect(after.settings.folderPicture == nil)
        #expect(after.settings.layout == .list)
        #expect(after.settings.collapsedGroups == ["A"])
        // Removing a picture that is not there changes nothing, and creates no entry.
        #expect(records.setFolderPicture(nil, for: context(documents), limit: 100, date: date).isEmpty)
        #expect(records.setFolderPicture(nil, for: context(music, .music), limit: 100, date: date).isEmpty)
        #expect(records.entry(for: context(music, .music)) == nil)
        // A pinned folder keeps its complete preset and its pin.
        try change(&records, context(music, .music)) { $0.layout = .content; $0.pinned = true }
        records.setFolderPicture(picture, for: context(music, .music), limit: 100, date: date)
        let pinned = try resolve(context(music, .music), records)
        #expect(pinned.settings.pinned && pinned.settings.layout == .content && pinned.settings.folderPicture == picture)
        // The picture survives the file round trip.
        let decoded = try JSONDecoder().decode(Records.self, from: JSONEncoder().encode(records))
        #expect(decoded.entry(for: context(music, .music))?.folderPicture == picture)
    }

    @Test func cloudFoldersGetTheStatusColumn() throws {
        let resolution = try resolve(context(documents, .generalItems, volume: .cloud, cloud: true), Records())
        #expect(resolution.settings.columns.map(\.key) == [.name, .cloudStatus, .dateModified, .type, .size])
    }

    @Test func librariesAreKeyedByLibraryAndGroupedByFolder() throws {
        var records = Records()
        let library = Resolver.Context.library(.music, optimizedFor: .music)
        let resolution = try resolve(library, records)
        #expect(resolution.settings.groupBy == .libraryLocation)
        #expect(resolution.settings.template == .music)
        try change(&records, library) { $0.layout = .tiles }
        #expect(records.libraries["music"] != nil)
        #expect(records.folderCount == 0)
        #expect(try resolve(library, records).settings.layout == .tiles)
    }

    @Test func virtualLocationsShareOneRecordPerTemplate() throws {
        var records = Records()
        try change(&records, .virtual(.searchResults)) { $0.layout = .content }
        #expect(records.virtualLocations.keys.sorted() == ["searchResults"])
        #expect(try resolve(.virtual(.searchResults), records).settings.layout == .content, "the next search uses Content too")
        #expect(try resolve(.virtual(.trash), records).settings.layout == .details)
        #expect(Resolver.resolve(.virtual(.folderType(.home)), records: records, rememberFolderViews: true, vetoes: .init()) == nil)
    }

    // MARK: Apply to Folders / Reset Folders (B.4.5)

    @Test func applyToFoldersClearsUnpinnedEntriesOfTheType() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .list; $0.collapsedGroups = ["g"]; $0.expandedFolders = [.init(relativePath: "x")] }
        try change(&records, context(invoices)) { $0.layout = .content; $0.pinned = true }
        try change(&records, context(music, .music)) { $0.layout = .list }
        #expect(records.hasPinnedEntries(of: .documents))
        let before = records
        let snapshot = records.applyToFolders(of: .documents, preset: try tiles())
        let lettersNow = try resolve(context(letters), records)
        #expect(lettersNow.settings.layout == .tiles)
        #expect(lettersNow.settings.collapsedGroups == ["g"], "non-preset fields are kept")
        #expect(lettersNow.settings.expandedFolders.count == 1, "expansion is kept")
        #expect(try resolve(context(invoices), records).settings.layout == .content, "pinned folders keep their view")
        #expect(try resolve(context(music, .music), records).settings.layout == .list, "other types are untouched")
        #expect(try resolve(context(Key(volume: "VOL", fileID: 50, path: "/Other")), records).settings.layout == .tiles)
        records.restore(snapshot)
        #expect(records == before, "undoable once")
    }

    @Test func resetFoldersReturnsToTheBuiltInView() throws {
        var records = Records()
        records.applyToFolders(of: .documents, preset: try tiles())
        try change(&records, context(letters)) { $0.layout = .list }
        let before = records
        let snapshot = records.resetFolders(of: .documents)
        #expect(try resolve(context(letters), records).settings.preset == FolderTemplates.builtInPreset(for: .documents))
        #expect(records.templateDefaults.isEmpty)
        records.restore(snapshot)
        #expect(records == before)
    }

    @Test func resetThisFolderClearsPresetAndPin() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .list; $0.pinned = true }
        let snapshot = records.resetThisFolder(context(letters))
        let resolution = try resolve(context(letters), records)
        #expect(!resolution.settings.pinned)
        #expect(resolution.presetSource == .builtInTemplate)
        records.restore(snapshot)
        #expect(try resolve(context(letters), records).settings.pinned)
    }

    @Test func resetAllFolders() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .list }
        try change(&records, context(invoices)) { $0.pinned = true }
        records.applyToFolders(of: .documents, preset: try tiles())
        records.applyToSubfolders(of: home, preset: try tiles())
        var keepingPins = records
        keepingPins.resetAllFolders(includingPinned: false)
        #expect(keepingPins.folderCount == 1)
        #expect(keepingPins.templateDefaults.isEmpty && keepingPins.subtreeRules.isEmpty)
        records.resetAllFolders(includingPinned: true)
        #expect(records.folderCount == 0)
    }

    @Test func applyToSubfoldersReachesRememberedAndFutureDescendants() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .list }
        try change(&records, context(invoices)) { $0.layout = .content; $0.pinned = true }
        try change(&records, context(music, .music)) { $0.layout = .smallIcons }
        let preset = try tiles()
        let snapshot = records.applyToSubfolders(of: documents, preset: preset)
        #expect(try resolve(context(letters), records).settings.layout == .tiles)
        #expect(try resolve(context(invoices), records).settings.layout == .content, "pinned descendants are skipped")
        #expect(try resolve(context(music, .music), records).settings.layout == .smallIcons, "outside the folder")
        #expect(try resolve(context(Key(volume: "VOL", fileID: 70, path: "/Users/alex/Documents/Later/Deep")), records).settings.layout == .tiles)
        #expect(try resolve(context(documents), records).presetSource == .builtInTemplate, "the folder itself is not a descendant")
        records.restore(snapshot)
        #expect(records.subtreeRules.isEmpty)
        #expect(try resolve(context(letters), records).settings.layout == .list)
    }

    @Test func useAsDefaultsForAllFolders() throws {
        var records = Records()
        records.applyToAllFolderTypes(preset: try tiles())
        #expect(Set(records.templateDefaults.keys) == ["generalItems", "documents", "pictures", "music", "videos", "downloads"])
        #expect(try resolve(.virtual(.trash), records).settings.layout == .details)
    }

    // MARK: LRU and identity (VIEW-070)

    @Test func lruEvictsTheLeastRecentlyUsedUnpinnedEntry() throws {
        var records = Records()
        let limit = 1000
        let pinnedKey = Key(volume: "VOL", fileID: 1_000_000, path: "/pinned")
        let pinnedResolution = try resolve(context(pinnedKey), records)
        var pinned = pinnedResolution.settings
        pinned.pinned = true
        records.record(pinned, for: context(pinnedKey), basePreset: pinnedResolution.basePreset, rememberFolderViews: true, limit: limit, date: Date(timeIntervalSince1970: 0))
        for index in 0..<1001 {
            let key = Key(volume: "VOL", fileID: UInt64(index + 1), path: "/f\(index)")
            records.recordVisit(for: context(key), detectedTemplate: .generalItems, source: .detected, rememberFolderViews: true, limit: limit,
                                date: Date(timeIntervalSince1970: Double(index + 1)))
        }
        #expect(records.folderCount == limit)
        #expect(records.entry(for: context(pinnedKey))?.pinned == true, "pinned entries are never evicted")
        #expect(records.entry(for: context(Key(volume: "VOL", fileID: 1, path: "/f0"))) == nil)
        #expect(records.entry(for: context(Key(volume: "VOL", fileID: 2, path: "/f1"))) == nil)
        #expect(records.entry(for: context(Key(volume: "VOL", fileID: 1001, path: "/f1000"))) != nil)
    }

    @Test func renameAndMoveKeepTheEntry() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .tiles }
        // Same volume and file ID at a new path: still found.
        let moved = Key(volume: "VOL", fileID: 11, path: "/Users/alex/Archive/Letters 2025")
        #expect(try resolve(context(moved), records).settings.layout == .tiles)
        // Path-keyed entries (volumes without stable IDs) follow `folderMoved`.
        let smb = Key(path: "/Volumes/share/Projects")
        try change(&records, context(smb, volume: .network)) { $0.layout = .list }
        let child = Key(path: "/Volumes/share/Projects/Sub")
        try change(&records, context(child, volume: .network)) { $0.layout = .content }
        records.folderMoved(from: smb, to: Key(path: "/Volumes/share/Old Projects"))
        #expect(try resolve(context(Key(path: "/Volumes/share/Old Projects"), volume: .network), records).settings.layout == .list)
        #expect(try resolve(context(Key(path: "/Volumes/share/Old Projects/Sub"), volume: .network), records).settings.layout == .content)
        #expect(try resolve(context(smb, volume: .network), records).presetSource == .builtInTemplate)
    }

    @Test func aDifferentFolderAtTheSamePathDoesNotInheritTheEntry() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .tiles }
        let recreated = Key(volume: "VOL", fileID: 999, path: letters.path)
        #expect(try resolve(context(recreated), records).presetSource == .builtInTemplate)
    }

    @Test func folderKeys() {
        #expect(Key(path: "/a/b/").path == "/a/b")
        #expect(Key(path: "").path == "/")
        #expect(Key(volume: "V", fileID: 3, path: "/x").storageID == "id:V:3")
        #expect(Key(path: "/x").storageID == "path:/x")
        #expect(Key(path: "/a").contains(Key(path: "/a/b")))
        #expect(!Key(path: "/a").contains(Key(path: "/ab")))
        #expect(!Key(path: "/a").contains(Key(path: "/a")))
        #expect(Key(path: "/").contains(Key(path: "/x")))
        #expect(Resolver.VolumeClass.localRotational.allowsContentSniffing)
        #expect(!Resolver.VolumeClass.network.allowsContentSniffing)
        #expect(Resolver.VolumeClass.localSlow.usesNetworkPolicy)
    }

    // MARK: Coding (B.4.6)

    @Test func recordsRoundTripInTheAppendixShape() throws {
        var records = Records()
        try change(&records, context(letters)) { $0.layout = .tiles; $0.collapsedGroups = ["b", "a"] }
        try change(&records, context(invoices)) { $0.pinned = true }
        records.applyToFolders(of: .music, preset: try tiles())
        records.optimizeFolder(context(documents), for: .pictures, alsoSubfolders: true, limit: 100, date: date)
        try change(&records, .virtual(.trash)) { $0.layout = .list }
        try change(&records, .library(.pictures, optimizedFor: .pictures)) { $0.layout = .content }
        let data = try JSONEncoder().encode(records)
        let decoded = try JSONDecoder().decode(Records.self, from: data)
        #expect(decoded == records)
        let json = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(json["version"] as? Int == 1)
        let entries = try #require(json["entries"] as? [[String: Any]])
        #expect(entries.count == 3)
        let first = try #require(entries.first { ($0["key"] as? [String: Any])?["path"] as? String == letters.path })
        #expect((first["key"] as? [String: Any])?["volume"] as? String == "VOL")
        #expect((first["key"] as? [String: Any])?["fileID"] as? Int == 11)
        #expect(first["lastUsed"] as? String == "2027-01-15T08:00:00Z")
        let settings = try #require(first["settings"] as? [String: Any])
        #expect(settings["folderType"] as? String == "documents")
        #expect(settings["collapsedGroups"] as? [String] == ["a", "b"])
        #expect((json["templateDefaults"] as? [String: Any])?["music"] != nil)
        let rules = try #require(json["subtreeRules"] as? [[String: Any]])
        #expect(rules.first?["folderType"] as? String == "pictures")
        #expect((json["libraries"] as? [String: Any])?["pictures"] != nil)
        #expect((json["virtualLocations"] as? [String: Any])?["trash"] != nil)
    }

    @Test func tolerantDecodingSkipsBrokenParts() throws {
        let json = """
        {"version": 1,
         "entries": [
           {"key": {"path": "/ok"}, "settings": {"folderType": "music", "preset": {"layout": "tiles", "gridSpacing": 9}}, "lastUsed": "2026-01-01T00:00:00Z"},
           {"key": {"path": "/broken"}, "settings": {"folderType": "noSuchType"}},
           {"settings": {"folderType": "music"}},
           42
         ],
         "templateDefaults": {"documents": {"layout": "list", "sort": [], "columns": []}, "bogus": {"layout": "list"}},
         "subtreeRules": [{"key": {"path": "/r"}, "folderType": "videos"}, {"nonsense": true}]}
        """
        let records = try JSONDecoder().decode(Records.self, from: Data(json.utf8))
        #expect(records.folderCount == 1)
        let entry = try #require(records.entry(for: context(Key(path: "/ok"))))
        #expect(entry.template == .music)
        #expect(entry.patch.gridSpacing == 2.0, "clamped on load")
        #expect(entry.lastUsed == Date(timeIntervalSince1970: 1_767_225_600))
        #expect(Array(records.templateDefaults.keys) == ["documents"])
        #expect(records.subtreeRules.count == 1)
    }
}
