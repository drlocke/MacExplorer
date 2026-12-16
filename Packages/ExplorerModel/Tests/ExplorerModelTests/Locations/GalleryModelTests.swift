import ExplorerCore
import ExplorerSearch
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerModel

/// PANE-058, PANE-062, PANE-066: the Gallery.
@Suite(.timeLimit(.minutes(3)), .limitedConcurrency)
@MainActor
struct GalleryModelTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()

    private func date(_ year: Int, _ month: Int, _ day: Int = 15) -> Date {
        Self.calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    private func photo(_ path: String, taken: Date? = nil, created: Date? = nil, modified: Date? = nil) -> FileItem {
        var item = FileItem(url: URL(filePath: path), kind: .file, contentType: .jpeg, dateCreated: created, dateModified: modified)
        if let taken { item.extra[.dateTaken] = .date(taken) }
        return item
    }

    @Test func theDefaultCollectionIsPicturesDesktopAndDownloads() async throws {
        let fixture = try await ModelFixture.make()
        #expect(fixture.app.gallery.collection.map(\.url.modelPath) == [fixture.home + "/Pictures", fixture.home + "/Desktop", fixture.home + "/Downloads"])
        #expect(LocalizationOverride.withLanguage("de") { GalleryModel.allCollectionsTitle } == "Alle Sammlungen")
        #expect(LocalizationOverride.withLanguage("en") { GalleryModel.manageCollectionTitle } == "Manage Collection…")
        #expect(LocalizationOverride.withLanguage("de") { GalleryModel.manageCollectionTitle } == "Sammlung verwalten\u{00A0}…")
    }

    @Test func subfoldersOfIncludedFoldersAreListedOnce() async throws {
        let fixture = try await ModelFixture.make()
        try await fixture.set([StoredBookmark.path("~/Pictures"), .path("~/Pictures/Holiday"), .path("~/Pictures")],
                              for: AppSettings.Keys.navigationGalleryCollection)
        try await eventuallyOnMain("collection") { fixture.app.gallery.collection.count == 1 }
    }

    @Test func imagesArePlacedByDateTakenThenCreation() {
        let items = [
            photo("/p/exif2020.jpg", taken: date(2020, 3), modified: date(2026, 9)),
            photo("/p/noexif.jpg", created: date(2025, 7), modified: date(2026, 1)),
            photo("/p/recent.jpg", taken: date(2026, 9)),
        ]
        let timeline = GalleryModel.timeline(for: items, sort: .dateTakenNewest, filter: nil, calendar: Self.calendar, locale: Locale(identifier: "en_US"))
        #expect(timeline.sections.map(\.id) == ["2026-09", "2025-07", "2020-03"])
        #expect(timeline.itemIDs.map(\.rawValue) == ["/p/recent.jpg", "/p/noexif.jpg", "/p/exif2020.jpg"])
        #expect(timeline.sections.map(\.title) == ["September 2026", "July 2025", "March 2020"])
        let oldest = GalleryModel.timeline(for: items, sort: .dateTakenOldest, filter: nil, calendar: Self.calendar, locale: Locale(identifier: "en_US"))
        #expect(oldest.sections.map(\.id) == ["2020-03", "2025-07", "2026-09"])
        let modified = GalleryModel.timeline(for: items, sort: .dateModified, filter: nil, calendar: Self.calendar, locale: Locale(identifier: "en_US"))
        #expect(modified.sections.first?.id == "2026-09" && modified.itemIDs.first?.rawValue == "/p/exif2020.jpg")
        let byName = GalleryModel.timeline(for: items, sort: .name, filter: nil, calendar: Self.calendar, locale: Locale(identifier: "en_US"))
        #expect(byName.sections.count == 1 && byName.itemIDs.map(\.rawValue) == ["/p/exif2020.jpg", "/p/noexif.jpg", "/p/recent.jpg"])
    }

    @Test func monthTitlesAndScrubberMarksAreLocalized() {
        let items = [photo("/p/a.jpg", taken: date(2025, 3)), photo("/p/b.jpg", taken: date(2025, 3, 2)), photo("/p/c.jpg", taken: date(2024, 12))]
        let timeline = GalleryModel.timeline(for: items, sort: .dateTakenNewest, filter: nil, calendar: Self.calendar, locale: Locale(identifier: "de_DE"))
        #expect(timeline.sections.map(\.title) == ["März 2025", "Dezember 2024"])
        #expect(timeline.marks.map(\.isYear) == [true, true])
        #expect(timeline.marks.map(\.label) == ["2025", "2024"])
        #expect(timeline.marks.first?.fraction == 0)
        #expect(abs((timeline.marks.last?.fraction ?? 0) - 2.0 / 3.0) < 0.0001)
        #expect(timeline.section(atFraction: 0.9)?.id == "2024-12")
        #expect(timeline.section(atFraction: 0)?.id == "2025-03")
        #expect(timeline.adjacentSection(to: "2025-03", forward: true)?.id == "2024-12")
        #expect(timeline.adjacentSection(to: "2024-12", forward: true) == nil)
    }

    @Test func theCollectionFilterAndPackagesNarrowTheTimeline() {
        let items = [
            photo("/Users/alex/Pictures/a.jpg", taken: date(2025, 1)),
            photo("/Users/alex/Desktop/b.jpg", taken: date(2025, 2)),
            photo("/Users/alex/Pictures/Photos Library.photoslibrary/originals/c.jpg", taken: date(2025, 3)),
            FileItem(url: URL(filePath: "/Users/alex/Pictures/Sub", directoryHint: .isDirectory), kind: .folder),
        ]
        let all = GalleryModel.timeline(for: items, sort: .dateTakenNewest, filter: nil, calendar: Self.calendar, locale: Locale(identifier: "en_US"))
        #expect(all.itemIDs.count == 2)
        let pictures = GalleryModel.timeline(for: items, sort: .dateTakenNewest, filter: URL(filePath: "/Users/alex/Pictures"), calendar: Self.calendar,
                                             locale: Locale(identifier: "en_US"))
        #expect(pictures.itemIDs.map(\.rawValue) == ["/Users/alex/Pictures/a.jpg"])
    }

    @Test func theCollectionFilterIsKeptPerTab() async throws {
        let fixture = try await ModelFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let pictures = try #require(fixture.app.gallery.collection.first)
        #expect(fixture.app.gallery.collectionFilter(of: tab) == nil)
        fixture.app.gallery.setCollectionFilter(pictures, in: tab)
        #expect(fixture.app.gallery.collectionFilter(of: tab) == pictures)
        #expect(tab.makeState().galleryCollectionFilter == pictures.url.modelPath)
        let other = window.openTab(at: .gallery, activate: false)
        #expect(fixture.app.gallery.collectionFilter(of: other) == nil)
    }

    @Test func sortAndSizeArePersisted() async throws {
        let fixture = try await ModelFixture.make()
        let gallery = fixture.app.gallery
        #expect(gallery.sort == .dateTakenNewest && gallery.thumbnailSize == 180)
        gallery.setSort(.dateTakenOldest)
        gallery.setThumbnailSize(1_000)
        try await eventuallyOnMain("settings") { gallery.sort == .dateTakenOldest && gallery.thumbnailSize == 400 }
        gallery.setThumbnailSize(10)
        try await eventuallyOnMain("clamped") { gallery.thumbnailSize == 80 }
    }

    @Test func theGalleryRunsALiveQueryOverTheCollection() async throws {
        let fixture = try await ModelFixture.make(settings: [AppSettings.Keys.searchLiveResults.name: .bool(false)])
        let tab = try await fixture.open(.gallery, untilFinal: false)
        let request = try #require(fixture.fakes.search.startedRequests.last)
        #expect(request.scope == .gallery && request.query.isEmpty)
        #expect(tab.capabilities.viewTemplate == nil && !tab.capabilities.canPaste && tab.capabilities.itemsComeFromSeveralFolders)
        let first = photo(fixture.home + "/Pictures/a.jpg", taken: date(2025, 1))
        let inside = photo(fixture.home + "/Pictures/Photos Library.photoslibrary/b.jpg", taken: date(2025, 1))
        fixture.fakes.search.send(.added([SearchHit(item: first, sources: [.spotlight]), SearchHit(item: inside, sources: [.spotlight])]))
        fixture.fakes.search.send(.finished(SearchSummary(hitCount: 2)))
        try await fixture.waitForItems(of: tab) { $0.map(\.name) == ["a.jpg"] }
        let added = photo(fixture.home + "/Desktop/new.jpg", taken: date(2025, 2))
        fixture.fakes.search.send(.added([SearchHit(item: added, sources: [.spotlight])]))
        try await fixture.waitForItems(of: tab, "live even with search.liveResults off") { $0.count == 2 }
        fixture.fakes.search.send(.removed([first.id]))
        try await fixture.waitForItems(of: tab, "removals apply") { $0.map(\.name) == ["new.jpg"] }
        let timeline = await fixture.app.gallery.timeline(for: tab)
        #expect(timeline.itemIDs == [added.id])
    }

    @Test func changingTheCollectionRestartsTheQuery() async throws {
        let fixture = try await ModelFixture.make()
        _ = try await fixture.open(.gallery, untilFinal: false)
        let before = fixture.fakes.search.startedRequests.count
        try await fixture.set([StoredBookmark.path("~/Pictures")], for: AppSettings.Keys.navigationGalleryCollection)
        try await eventuallyOnMain("restarted") { fixture.fakes.search.startedRequests.count == before + 1 }
        #expect(fixture.app.searchLocations().galleryRoots.map(\.modelPath) == [fixture.home + "/Pictures"])
    }
}
