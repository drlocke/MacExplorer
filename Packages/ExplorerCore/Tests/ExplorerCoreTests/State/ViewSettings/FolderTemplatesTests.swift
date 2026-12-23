import Foundation
import Testing
@testable import ExplorerCore

struct FolderTemplatesTests {
    /// The template rows of Appendix C §C.2.1 and §C.2.2 (template → layout name and columns).
    static let appendixTemplates: [String: (layout: String, columns: [(String, Double)])] = {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        guard let text = try? String(contentsOf: root.appending(path: "docs/plan/appendix-c-properties.md"), encoding: .utf8) else { return [:] }
        let rowNames: [String: String] = [
            "`generalItems`": "generalItems", "`documents`": "documents", "`pictures`": "pictures", "`music`": "music",
            "`videos`": "videos", "`downloads`": "downloads", "This Mac": "thisMac", "Network": "network",
            "Network host (share list)": "networkHost", "Trash": "trash", "Search results (template `searchResults`)": "searchResults",
            "Tag view (template `tagResults`)": "tagResults", "Archive (inside)": "archive", "Libraries (root)": "libraries",
            "Disk space: folders": "storage", "Disk space: largest files": "largestFiles", "Disk space: duplicates": "duplicates",
        ]
        var result: [String: (String, [(String, Double)])] = [:]
        var inSection = false
        for line in text.split(separator: "\n") {
            if line.hasPrefix("### C.2.1") || line.hasPrefix("### C.2.2") { inSection = true; continue }
            if line.hasPrefix("### C.2.3") { inSection = false }
            guard inSection, line.hasPrefix("| ") else { continue }
            let cells = line.dropFirst(2).components(separatedBy: " | ")
            guard let template = rowNames[cells[0].trimmingCharacters(in: .whitespaces)] else { continue }
            let isC21 = cells[0].hasPrefix("`")
            let layout = isC21 ? cells[2] : cells[1]
            let columnsCell = isC21 ? cells[3] : cells[2]
            let regex = /`([A-Za-z]+)` (\d+)/
            let columns = columnsCell.matches(of: regex).map { (String($0.output.1), Double($0.output.2) ?? 0) }
            result[template] = (layout.trimmingCharacters(in: .whitespaces), columns)
        }
        return result
    }()

    @Test func appendixTablesAreReadable() {
        #expect(Self.appendixTemplates.count == 17)
    }

    /// Devices (DEV-028) and All Tags (MAC-G020) are specified outside Appendix C §C.2.
    @Test(arguments: FolderTemplates.TemplateID.allWithViews.filter { $0 != .device && $0 != .allTags })
    func templateColumnsAndLayoutEqualAppendixC(template: FolderTemplates.TemplateID) throws {
        let row = try #require(Self.appendixTemplates[template.rawValue], "\(template)")
        let preset = try #require(FolderTemplates.builtInPreset(for: template))
        #expect(preset.columns.map(\.key.rawValue) == row.columns.map(\.0), "\(template)")
        // Exactly the appendix widths (VIEW-020, DEV-004, DEV-098); the measured descriptor
        // widths of PropertyCatalog+Widths apply only to columns added later.
        #expect(preset.columns.map(\.width) == row.columns.map(\.1), "\(template)")
        let layoutName: String = switch preset.layout {
        case .details: "Details"
        case .largeIcons: "Large icons"
        case .tiles: "Tiles"
        default: "other"
        }
        #expect(row.layout.hasPrefix(layoutName), "\(template): \(row.layout)")
    }

    static let sortAndGroup: [(FolderTemplates.TemplateID, [ExplorerCore.SortDescriptor], PropertyKey?, Bool)] = [
        (.generalItems, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.documents, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.pictures, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.music, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.videos, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.downloads, [ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)], .dateModified, false),
        (.searchResults, [ExplorerCore.SortDescriptor(key: .searchRank, ascending: false), ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)], nil, true),
        (.tagResults, [ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)], nil, true),
        (.trash, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.thisMac, [ExplorerCore.SortDescriptor(key: .name)], .thisMacGroup, true),
        (.network, [ExplorerCore.SortDescriptor(key: .name)], .networkCategory, true),
        (.networkHost, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.archive, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.libraries, [ExplorerCore.SortDescriptor(key: .name)], nil, true),
        (.folderType(.storage), [ExplorerCore.SortDescriptor(key: .storageSize, ascending: false)], nil, true),
        (.folderType(.largestFiles), [ExplorerCore.SortDescriptor(key: .storageSize, ascending: false)], nil, true),
        (.folderType(.duplicates), [ExplorerCore.SortDescriptor(key: .name)], .duplicateGroup, true),
    ]

    @Test(arguments: sortAndGroup)
    func sortAndGrouping(template: FolderTemplates.TemplateID, sort: [ExplorerCore.SortDescriptor], group: PropertyKey?, groupAscending: Bool) throws {
        let preset = try #require(FolderTemplates.builtInPreset(for: template))
        #expect(preset.sort == sort)
        #expect(preset.groupBy == group)
        #expect(preset.groupAscending == groupAscending)
    }

    @Test func generalItemsExactWindowsDefaults() throws {
        // VIEW-020: Name 250, Date modified 130, Type 140, Size 90, Details, Name ↑, not grouped.
        let preset = try #require(FolderTemplates.builtInPreset(for: .generalItems))
        #expect(preset.layout == .details)
        #expect(preset.columns == [ColumnSetting(.name, width: 250), ColumnSetting(.dateModified, width: 130), ColumnSetting(.type, width: 140), ColumnSetting(.size, width: 90)])
        #expect(preset.groupBy == nil)
        #expect(preset.showsSortIndicator)
        #expect(preset.iconSize == 48)
        #expect(preset.showIconPreview && !preset.showItemInfo && preset.labelPosition == .bottom && preset.gridSpacing == 1)
        #expect(preset.background == .default && preset.detailsIconSize == 16 && preset.calculateFolderSizes == nil)
    }

    @Test func thisMacDetailsColumnsHaveTheAppendixWidths() throws {
        // DEV-004: Name, Type, Total Size, Free Space at 200/140/90/90, also after Reset Columns.
        let expected = [ColumnSetting(.name, width: 200), ColumnSetting(.type, width: 140), ColumnSetting(.totalSize, width: 90), ColumnSetting(.freeSpace, width: 90)]
        #expect(try #require(FolderTemplates.builtInPreset(for: .thisMac)).columns == expected)
        #expect(PropertyCatalog.defaultView(for: .thisMac).columns.map { ColumnSetting($0.key, width: $0.width) } == expected)
    }

    @Test func trashColumnsHaveTheAppendixWidths() throws {
        // DEV-098: Name, Original Location, Date Deleted, Size, Item type, Date modified at
        // 250/250/130/90/140/130, sorted by Name ascending, also after Reset Columns.
        let expected = [
            ColumnSetting(.name, width: 250), ColumnSetting(.originalLocation, width: 250), ColumnSetting(.dateDeleted, width: 130),
            ColumnSetting(.size, width: 90), ColumnSetting(.type, width: 140), ColumnSetting(.dateModified, width: 130),
        ]
        let preset = try #require(FolderTemplates.builtInPreset(for: .trash))
        #expect(preset.columns == expected)
        #expect(preset.sort == [ExplorerCore.SortDescriptor(key: .name, ascending: true)])
        #expect(PropertyCatalog.defaultView(for: .trash).columns.map { ColumnSetting($0.key, width: $0.width) } == expected)
    }

    @Test func templatePresetsAndDefaultViewsAgreeOnColumnsAndWidths() throws {
        // Reset Columns to Default (PropertyCatalog.defaultView) restores the same columns and
        // widths as a new folder of the template (FolderTemplates).
        for template in FolderTemplates.TemplateID.allWithViews where template != .device {
            let preset = try #require(FolderTemplates.builtInPreset(for: template))
            let view = PropertyCatalog.defaultView(for: PropertyCatalog.ViewTemplate(folderType: template.folderType))
            #expect(preset.columns == view.columns.map { ColumnSetting($0.key, width: $0.width) }, "\(template)")
        }
    }

    @Test func picturesAndVideosOpenInLargeIconsAt96Points() throws {
        for template in [FolderTemplates.TemplateID.pictures, .videos, .network, .networkHost, .libraries] {
            let preset = try #require(FolderTemplates.builtInPreset(for: template))
            #expect(preset.layout == .largeIcons, "\(template)")
            #expect(preset.iconSize == 96, "\(template)")
        }
        #expect(FolderTemplates.builtInPreset(for: .thisMac)?.layout == .tiles)
    }

    @Test func searchResultsShowNoSortIndicatorUntilAHeaderIsClicked() throws {
        let preset = try #require(FolderTemplates.builtInPreset(for: .searchResults))
        #expect(!preset.showsSortIndicator)
        #expect(preset.columns.last?.key == .folder)
    }

    @Test func homeAndGalleryHaveNoViewSettings() {
        #expect(FolderTemplates.builtInPreset(for: .folderType(.home)) == nil)
        #expect(FolderTemplates.builtInPreset(for: .folderType(.gallery)) == nil)
        #expect(!FolderTemplates.TemplateID.folderType(.home).hasViewSettings)
        #expect(ViewSettings(builtIn: .folderType(.gallery)) == nil)
        #expect(FolderTemplates.templateID(for: .home) == nil)
        #expect(FolderTemplates.templateID(for: .gallery) == nil)
    }

    @Test func deviceTemplateShowsTheBasicColumns() throws {
        let preset = try #require(FolderTemplates.builtInPreset(for: .device))
        #expect(preset.columnKeys == [.name, .date, .size, .type])
    }

    @Test func cloudOverlayInsertsStatusAfterName() throws {
        let preset = try #require(FolderTemplates.builtInPreset(for: .generalItems))
        let overlaid = FolderTemplates.applyingCloudOverlay(to: preset)
        #expect(overlaid.columnKeys == [.name, .cloudStatus, .dateModified, .type, .size])
        #expect(overlaid.columns[1].width == 56)
        #expect(FolderTemplates.applyingCloudOverlay(to: overlaid) == overlaid)
    }

    @Test func libraryPresetGroupsByFolder() {
        let music = FolderTemplates.libraryPreset(optimizedFor: .music)
        #expect(music.groupBy == .libraryLocation)
        #expect(music.columnKeys == [.name, .track, .title, .artist, .album])
        #expect(FolderTemplates.libraryPreset(optimizedFor: .trash).columnKeys == [.name, .dateModified, .type, .size])
    }

    @Test func templateIdentifiersAndRawValues() {
        #expect(FolderTemplates.TemplateID.allWithViews.map(\.rawValue) == [
            "generalItems", "documents", "pictures", "music", "videos", "downloads", "searchResults", "tagResults", "trash",
            "thisMac", "network", "networkHost", "archive", "libraries", "device", "allTags", "storage", "largestFiles", "duplicates",
        ])
        #expect(FolderTemplates.TemplateID(rawValue: "tagResults") == .tagResults)
        #expect(FolderTemplates.TemplateID(rawValue: "tagView") == .tagResults, "legacy spelling")
        #expect(FolderTemplates.TemplateID(rawValue: "downloads") == .downloads)
        #expect(FolderTemplates.TemplateID(rawValue: "unknown") == nil)
        #expect(FolderTemplates.TemplateID.downloads.folderType == .downloads)
        #expect(FolderTemplates.TemplateID.downloads.folderType.optimizeForChoice == .generalItems)
        #expect(!FolderTemplates.TemplateID.downloads.isUserSelectable)
        #expect(!FolderTemplates.TemplateID.downloads.isVirtualLocation)
        #expect(FolderTemplates.TemplateID.userSelectable == [.generalItems, .documents, .pictures, .music, .videos])
        #expect(FolderTemplates.TemplateID.trash.isVirtualLocation)
        #expect(!FolderTemplates.TemplateID.documents.isVirtualLocation)
    }

    @Test func templateIDCoding() throws {
        let data = try JSONEncoder().encode([FolderTemplates.TemplateID.downloads, .tagResults, .music])
        #expect(String(decoding: data, as: UTF8.self) == #"["downloads","tagResults","music"]"#)
        #expect(try JSONDecoder().decode([FolderTemplates.TemplateID].self, from: Data(#"["tagResults"]"#.utf8)) == [.tagResults])
        #expect(try JSONDecoder().decode([FolderTemplates.TemplateID].self, from: Data(#"["tagView"]"#.utf8)) == [.tagResults])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(FolderTemplates.TemplateID.self, from: Data(#""columns""#.utf8)) }
    }

    /// `FolderType.downloads` and the `downloads` template are one template (B.4.2).
    @Test func downloadsSpellingsAreOneTemplate() throws {
        let spelled = FolderTemplates.TemplateID.folderType(.downloads)
        #expect(spelled == .downloads)
        #expect(Set([spelled, .downloads]).count == 1)
        #expect(FolderTemplates.TemplateID(folderType: .downloads) == .downloads)
        if case .downloads = FolderTemplates.TemplateID(folderType: .downloads) {} else { Issue.record("init(folderType:) spells Downloads as .downloads") }
        #expect(FolderTemplates.builtInPreset(for: spelled) == FolderTemplates.builtInPreset(for: .downloads))
        #expect(FolderTemplates.headerMenuExtras(for: spelled) == [.dateAdded, .whereFrom])
        #expect(spelled.rawValue == "downloads")
        #expect(try JSONEncoder().encode(spelled) == JSONEncoder().encode(FolderTemplates.TemplateID.downloads))
        LocalizationOverride.withLanguage("de") { #expect(spelled.title == "Downloads") }
    }

    @Test func virtualLocationTemplates() {
        let request = SearchRequest(query: "x", scope: .home)
        #expect(FolderTemplates.templateID(for: .trash) == .trash)
        #expect(FolderTemplates.templateID(for: .search(request)) == .searchResults)
        #expect(FolderTemplates.templateID(for: .tag(TagRef(name: "Red"))) == .tagResults)
        #expect(FolderTemplates.templateID(for: .thisMac) == .thisMac)
        #expect(FolderTemplates.templateID(for: .archive(archiveURL: URL(filePath: "/a.zip"), innerPath: "")) == .archive)
        #expect(FolderTemplates.templateID(for: .folder(URL(filePath: "/tmp"))) == nil)
        #expect(FolderTemplates.templateID(for: .allTags) == .allTags)
    }

    /// MAC-G020: "All Tags…" shows every tag with Name, Colour and Items columns (not the tag-view
    /// columns), sorted by name, in its own view record.
    @Test func allTagsFolderShowsNameColourAndItems() throws {
        let preset = try #require(FolderTemplates.builtInPreset(for: .allTags))
        #expect(preset.layout == .details)
        #expect(preset.columnKeys == [.name, .tagColor, .itemCount])
        #expect(preset.sort == [ExplorerCore.SortDescriptor(key: .name, ascending: true)])
        #expect(preset.groupBy == nil)
        #expect(FolderTemplates.TemplateID.allTags != .tagResults)
        #expect(FolderTemplates.TemplateID.allTags.isVirtualLocation)
        #expect(FolderTemplates.TemplateID(rawValue: "allTags") == .allTags)
        #expect(FolderTemplates.headerMenuExtras(for: .allTags).isEmpty)
        let view = PropertyCatalog.defaultView(for: .allTags)
        #expect(view.columnKeys == [.name, .tagColor, .itemCount])
        #expect(PropertyCatalog.ViewTemplate(folderType: .allTags) == .allTags)
        #expect(PropertyCatalog.ViewTemplate.allTags.folderType == .allTags)
        // Choose Details and the header menu offer the tag columns, not the file columns.
        let choose = PropertyCatalog.chooseDetailsList(for: .allTags, checked: preset.columnKeys).map(\.key)
        #expect(Array(choose.prefix(3)) == [.name, .tagColor, .itemCount])
        #expect(!choose.contains(.dateModified) && !choose.contains(.size) && !choose.contains(.folder))
        #expect(!PropertyCatalog.chooseDetailsList(for: .folder(URL(filePath: "/tmp"))).contains { $0.key == .tagColor })
        let header = PropertyCatalog.headerMenuColumns(for: .allTags, currentColumns: preset.columnKeys)
        #expect(header == [.name, .tagColor, .itemCount])
        LocalizationOverride.withLanguage("en") {
            #expect(PropertyCatalog.descriptor(for: .tagColor)?.title == "Color")
            #expect(PropertyCatalog.descriptor(for: .itemCount)?.title == "Items")
            #expect(FolderType.allTags.title == "All Tags")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(PropertyCatalog.descriptor(for: .tagColor)?.title == "Farbe")
            #expect(PropertyCatalog.descriptor(for: .itemCount)?.title == "Objekte")
            #expect(FolderType.allTags.title == "Alle Tags")
        }
    }

    /// MAC-G020: the Colour column shows the tag's colour, in Finder's colour order.
    @Test func tagItemsHaveAColourValue() throws {
        func tagItem(_ name: String, _ color: TagColor, count: Int64) -> FileItem {
            FileItem(id: ItemID(rawValue: "tag:\(name)"), url: URL(filePath: "/"), name: name, kind: .virtual,
                     tags: [FinderTag(name: name, color: color)], extra: [.itemCount: .integer(count)])
        }
        let red = tagItem("Rot", .red, count: 3)
        let plain = tagItem("Projekt", .none, count: 1)
        #expect(red.propertyValue(for: .tagColor) == .string("red"))
        #expect(plain.propertyValue(for: .tagColor) == .string("none"))
        #expect(red.propertyValue(for: .itemCount) == .integer(3))
        // Files with tags have no Colour value (the column belongs to All Tags).
        let file = FileItem(url: URL(filePath: "/tmp/a.txt"), kind: .file, tags: [FinderTag(name: "Rot", color: .red)])
        #expect(file.propertyValue(for: .tagColor) == .none)
        let enumeration = try #require(PropertyCatalog.descriptor(for: .tagColor)?.enumeration)
        #expect(enumeration.values.map(\.id) == ["red", "orange", "yellow", "green", "blue", "purple", "gray", "none"])
        for color in TagColor.allCases { #expect(enumeration.contains(PropertyEnumeration.tagColorID(color)), "\(color)") }
        LocalizationOverride.withLanguage("en") {
            #expect(enumeration.label(for: "red") == "Red")
            #expect(enumeration.label(for: "none") == "No Color")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(enumeration.label(for: "red") == "Rot")
            #expect(enumeration.label(for: "none") == "Keine Farbe")
        }
    }

    @Test func headerMenuExtras() {
        #expect(FolderTemplates.commonHeaderColumns == [.dateModified, .type, .size, .dateCreated, .authors, .categories, .tags, .title])
        #expect(FolderTemplates.headerMenuExtras(for: .pictures) == [.dateTaken, .dimensions, .rating, .cameraModel])
        #expect(FolderTemplates.headerMenuExtras(for: .downloads) == [.dateAdded, .whereFrom])
        #expect(FolderTemplates.headerMenuExtras(for: .generalItems, isCloudFolder: true, isInRepository: true) == [.cloudStatus, .availabilityStatus, .gitStatus, .gitLastCommitMessage, .gitLastCommitDate])
    }

    @Test func templateTitlesInEnglishAndGerman() {
        LocalizationOverride.withLanguage("en") {
            #expect(FolderTemplates.TemplateID.userSelectable.map(\.title) == ["General items", "Documents", "Pictures", "Music", "Videos"])
            #expect(FolderTemplates.TemplateID.downloads.title == "Downloads")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(FolderTemplates.TemplateID.userSelectable.map(\.title) == ["Allgemeine Objekte", "Dokumente", "Bilder", "Musik", "Videos"])
            #expect(FolderTemplates.TemplateID.archive.title == "Komprimierter Ordner")
            #expect(FolderTemplates.TemplateID.device.title == FolderType.device.title)
        }
        for template in FolderTemplates.TemplateID.allWithViews {
            #expect(template.titleKey == template.folderType.titleKey, "one set of folder type names")
        }
    }

    @Test func everyTemplateHasATitle() {
        let all = FolderTemplates.TemplateID.allWithViews + [.folderType(.home), .folderType(.gallery)]
        for language in ["en", "de"] {
            LocalizationOverride.withLanguage(language) {
                for template in all {
                    #expect(template.title != template.titleKey, "\(template) \(language)")
                }
            }
        }
    }
}
