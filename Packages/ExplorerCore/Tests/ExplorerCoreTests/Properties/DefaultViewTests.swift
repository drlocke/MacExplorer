import Foundation
import Testing
@testable import ExplorerCore

struct DefaultViewTests {
    private typealias Template = PropertyCatalog.ViewTemplate

    private func columns(_ template: Template) -> [String] {
        PropertyCatalog.defaultView(for: template).columns.map { "\($0.key.rawValue) \(Int($0.width))" }
    }

    @Test func folderTemplatesOfAppendixC() {
        let general = ["name 250", "dateModified 130", "type 140", "size 90"]
        #expect(columns(.generalItems) == general)
        #expect(columns(.documents) == general)
        #expect(columns(.pictures) == ["name 250", "date 130", "tags 140", "size 90", "rating 90"])
        #expect(columns(.music) == ["name 250", "track 40", "title 180", "artist 150", "album 150"])
        #expect(columns(.videos) == ["name 250", "date 130", "type 140", "size 90", "duration 80"])
        #expect(columns(.downloads) == general)
        #expect(PropertyCatalog.defaultView(for: .generalItems).layout == .details)
        #expect(PropertyCatalog.defaultView(for: .pictures).layout == .largeIcons)
        #expect(PropertyCatalog.defaultView(for: .videos).layout == .largeIcons)
        for template in [Template.generalItems, .documents, .pictures, .music, .videos] {
            let view = PropertyCatalog.defaultView(for: template)
            #expect(view.sort == [ExplorerCore.SortDescriptor(key: .name, ascending: true)])
            #expect(view.groupBy == nil)
        }
    }

    @Test func downloadsAreSortedAndGroupedByDateModifiedDescending() {
        let view = PropertyCatalog.defaultView(for: .downloads)
        #expect(view.sort == [ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)])
        #expect(view.groupBy == .dateModified && !view.groupAscending)
        #expect(!Template.downloads.isUserSelectable)
        #expect(Template.downloads.folderType == .downloads)
        #expect(Template.archiveSearch.folderType == nil)
    }

    @Test func cloudFoldersInsertTheStatusColumnAfterName() {
        let view = PropertyCatalog.defaultView(for: .generalItems, isCloudFolder: true)
        #expect(view.columns.map(\.key) == [.name, .cloudStatus, .dateModified, .type, .size])
        #expect(view.columns[1].width == 56)
        #expect(PropertyCatalog.defaultView(for: .music, isCloudFolder: true).columns[1].key == .cloudStatus)
        #expect(view.withCloudStatusColumn() == view)
    }

    @Test func virtualLocations() {
        #expect(columns(.thisMac) == ["name 200", "type 140", "totalSize 90", "freeSpace 90"])
        #expect(PropertyCatalog.defaultView(for: .thisMac).layout == .tiles)
        #expect(PropertyCatalog.defaultView(for: .thisMac).groupBy == .thisMacGroup)
        #expect(columns(.trash) == ["name 250", "originalLocation 250", "dateDeleted 130", "size 90", "type 140", "dateModified 130"])
        #expect(columns(.searchResults) == ["name 250", "dateModified 130", "type 140", "size 90", "folder 220"])
        #expect(columns(.tagResults) == ["name 250", "dateModified 130", "type 140", "size 90", "folder 220", "tags 140"])
        #expect(columns(.archive) == ["name 250", "type 140", "compressedSize 90", "passwordProtected 80", "size 90", "compressionRatio 60", "dateModified 130"])
        #expect(columns(.network) == ["name 200", "networkCategory 130", "workgroup 120", "networkLocation 200"])
        #expect(PropertyCatalog.defaultView(for: .network).groupBy == .networkCategory)
        #expect(PropertyCatalog.defaultView(for: .network).layout == .largeIcons)
        #expect(columns(.networkHost) == ["name 200", "type 140", "comments 250"])
        #expect(columns(.libraries) == ["name 250", "type 140"])
        #expect(columns(.homeRecent) == ["name 300", "dateAccessed 130", "location 250"])
        #expect(PropertyCatalog.defaultView(for: .homeRecent).isLayoutFixed)
        #expect(!PropertyCatalog.defaultView(for: .homeQuickAccess).isSortable)
        let gallery = PropertyCatalog.defaultView(for: .gallery)
        #expect(gallery.layout == nil && gallery.groupBy == .date && gallery.groupBucketKind == .month && !gallery.groupAscending)
        let search = PropertyCatalog.defaultView(for: .searchResults)
        #expect(search.isRelevanceSort)
        #expect(search.sort == [ExplorerCore.SortDescriptor(key: .searchRank, ascending: false), ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)])
        #expect(PropertyCatalog.defaultView(for: .tagResults).sort == [ExplorerCore.SortDescriptor(key: .dateModified, ascending: false)])
    }

    @Test func trashUsesTheItemTypeTitle() throws {
        let type = try #require(PropertyCatalog.descriptor(for: .type))
        #expect(LocalizationOverride.withLanguage("en") { type.title(in: .trash) } == "Item type")
    }

    @Test func everyTemplateColumnExistsInTheCatalog() {
        for template in Template.allCases {
            let view = PropertyCatalog.defaultView(for: template)
            #expect(view.columns.first?.key == .name, "\(template)")
            for column in view.columns + view.headerMenuExtras.map({ PropertyCatalog.ColumnDefault($0, 0) }) {
                #expect(PropertyCatalog.contains(column.key), "\(template): \(column.key)")
            }
            if let group = view.groupBy { #expect(PropertyCatalog.descriptor(for: group)?.isGroupable == true, "\(template)") }
        }
    }

    @Test func folderTypeMapping() {
        #expect(Template.allCases.prefix(14).map(\.rawValue) == [
            "generalItems", "documents", "pictures", "music", "videos", "downloads", "searchResults", "tagResults", "trash",
            "thisMac", "network", "networkHost", "archive", "libraries",
        ])
        for folderType in FolderType.allCases where folderType != .home && folderType != .device {
            #expect(Template(folderType: folderType).folderType == folderType, "\(folderType)")
        }
        #expect(Template(folderType: .tagView) == .tagResults)
        #expect(Template(folderType: .downloads) == .downloads)
        #expect(Template.downloads.folderType == .downloads)
        #expect(Template(folderType: .device) == .generalItems)
        #expect(Template.userSelectable.compactMap(\.folderType) == FolderType.userSelectable)
    }

    @Test func folderTypeTitles() {
        LocalizationOverride.withLanguage("de") {
            #expect(Template.userSelectable.map(\.title) == ["Allgemeine Objekte", "Dokumente", "Bilder", "Musik", "Videos"])
            #expect(Template.gallery.title == "Katalog")
        }
        LocalizationOverride.withLanguage("en") {
            #expect(Template.userSelectable.map(\.title) == ["General items", "Documents", "Pictures", "Music", "Videos"])
        }
    }

    @Test func headerMenuColumns() {
        let menu = PropertyCatalog.headerMenuColumns(for: .pictures, currentColumns: PropertyCatalog.defaultView(for: .pictures).columnKeys)
        #expect(Array(menu.prefix(5)) == [.name, .date, .tags, .size, .rating])
        #expect(menu.contains(.dateTaken) && menu.contains(.cameraModel) && menu.contains(.authors))
        #expect(Set(menu).count == menu.count)
        let cloud = PropertyCatalog.headerMenuColumns(for: .generalItems, currentColumns: [.name], context: .init(isCloudFolder: true, isInsideGitRepository: true))
        #expect(cloud.contains(.availabilityStatus) && cloud.contains(.gitStatus) && cloud.contains(.gitLastCommitMessage))
        let thisMac = PropertyCatalog.headerMenuColumns(for: .thisMac, currentColumns: PropertyCatalog.defaultView(for: .thisMac).columnKeys)
        #expect(thisMac == [.name, .type, .totalSize, .freeSpace, .fileSystem, .percentFull, .encryptionStatus, .protocol, .isReadOnly,
                            .mountPoint, .device, .volumeUUID, .purgeableSpace])
        let recent = PropertyCatalog.headerMenuColumns(for: .homeRecent, currentColumns: PropertyCatalog.defaultView(for: .homeRecent).columnKeys)
        #expect(recent.contains(.useCount))
    }

    @Test func sortAndGroupMenus() {
        let sortKeys = PropertyCatalog.sortByKeys(visibleColumns: [.name, .dateModified, .type, .size, .duration, .thisMacGroup])
        #expect(sortKeys == [.name, .dateModified, .type, .size, .dateCreated, .tags, .dateAdded, .dateAccessed, .duration])
        let groupKeys = PropertyCatalog.groupByKeys(visibleColumns: [.name, .path, .authors])
        #expect(groupKeys == [.name, .dateModified, .type, .size, .dateCreated, .tags, .dateAdded, .dateAccessed, .authors])
        #expect(PropertyCatalog.sortByKeys(forHeaderlessLayoutOf: .music).suffix(4) == [.track, .title, .artist, .album])
        #expect(PropertyCatalog.defaultGroupAscending(for: .dateModified) == false)
        #expect(PropertyCatalog.defaultGroupAscending(for: .type) == true)
    }

    @Test func libraryArrangements() {
        let pictures = PropertyCatalog.libraryArrangements(for: .pictures)
        #expect(pictures.map(\.key) == [.libraryLocation, .date, .date, .rating, .tags])
        #expect(pictures.map(\.bucketKind) == [nil, .month, .day, nil, nil])
        #expect(PropertyCatalog.libraryArrangements(for: .documents).map(\.key) == [.libraryLocation, .authors, .dateModified, .tags, .type, .name])
        let view = PropertyCatalog.libraryDefaultView(optimizedFor: .music)
        #expect(view.groupBy == .libraryLocation && view.columnKeys == PropertyCatalog.defaultView(for: .music).columnKeys)
    }
}

struct FolderTypeTitleTests {
    @Test func everyFolderTypeHasATitle() {
        for language in ["en", "de"] {
            LocalizationOverride.withLanguage(language) {
                for type in FolderType.allCases { #expect(!type.title.hasPrefix("folderType."), "\(type)") }
            }
        }
        #expect(LocalizationOverride.withLanguage("de") { FolderType.home.title } == "Start")
        #expect(LocalizationOverride.withLanguage("de") { FolderType.generalItems.title } == "Allgemeine Objekte")
        #expect(LocalizationOverride.withLanguage("en") { FolderType.tagView.title } == "Tag views")
        #expect(LocalizationOverride.withLanguage("en") { FolderType.downloads.title } == "Downloads")
    }

    /// B.4.2 raw values; `tagView` keeps its Swift name with the raw value `tagResults`. The All
    /// Tags folder (MAC-G020) has its own view record after them.
    @Test func folderTypeRawValuesFollowAppendixB() throws {
        #expect(FolderType.allCases.map(\.rawValue) == [
            "generalItems", "documents", "pictures", "music", "videos", "downloads", "home", "thisMac", "network",
            "networkHost", "trash", "libraries", "gallery", "searchResults", "tagResults", "archive", "device", "allTags",
            "storage", "largestFiles", "duplicates",
        ])
        #expect(FolderType(rawValue: "allTags") == .allTags)
        #expect(FolderType.tagView.rawValue == "tagResults")
        #expect(FolderType(rawValue: "tagResults") == .tagView)
        #expect(FolderType(rawValue: "tagView") == .tagView, "legacy spelling")
        #expect(FolderType(rawValue: "downloads") == .downloads)
        #expect(FolderType(rawValue: "nonsense") == nil)
        #expect(String(decoding: try JSONEncoder().encode([FolderType.tagView, .downloads]), as: UTF8.self) == #"["tagResults","downloads"]"#)
        #expect(try JSONDecoder().decode([FolderType].self, from: Data(#"["tagView","tagResults"]"#.utf8)) == [.tagView, .tagView])
        #expect(!FolderType.downloads.isUserSelectable)
        #expect(FolderType.allCases.filter(\.isUserSelectable) == FolderType.userSelectable)
        #expect(FolderType.music.optimizeForChoice == .music)
        #expect(FolderType.trash.optimizeForChoice == .generalItems)
    }

    @Test func nameColumnsCanHideExtensions() {
        let item = CoreModelFixtures.file("report.pdf")
        let formatter = ValueFormatter()
        #expect(formatter.string(for: item, key: .name) == "report.pdf")
        #expect(formatter.string(for: item, key: .name, nameFormatter: DisplayNameFormatter(showsExtensions: false)) == "report")
    }
}
