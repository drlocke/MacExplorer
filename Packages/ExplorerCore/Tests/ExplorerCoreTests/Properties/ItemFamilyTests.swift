import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

struct ItemFamilyTests {
    private typealias F = CoreModelFixtures
    typealias Family = PropertyCatalog.ItemFamily

    @Test(arguments: [
        ("photo.jpg", Family.image), ("clip.mp4", .video), ("song.mp3", .audio), ("paper.pdf", .pdf), ("letter.docx", .officeDocument),
        ("notes.txt", .text), ("main.swift", .text), ("mail.eml", .mail), ("site.webloc", .internetShortcut), ("data.bin", .otherFile),
        ("sheet.numbers", .officeDocument), ("text.rtf", .officeDocument),
    ])
    func familiesByType(name: String, family: Family) {
        #expect(PropertyCatalog.itemFamily(for: F.file(name)) == family)
    }

    @Test func familiesByKindAndLocation() {
        #expect(PropertyCatalog.itemFamily(for: F.folder("Folder")) == .folder)
        #expect(PropertyCatalog.itemFamily(for: F.file("Disk", kind: .volume)) == .volume)
        #expect(PropertyCatalog.itemFamily(for: F.file("Safari.app", kind: .package, contentType: .applicationBundle)) == .application)
        #expect(PropertyCatalog.itemFamily(for: F.file("Link", kind: .symlink)) == .link)
        #expect(PropertyCatalog.itemFamily(for: F.file("Alias", kind: .alias)) == .link)
        #expect(PropertyCatalog.itemFamily(for: F.file("a.txt"), in: .trash) == .trashItem)
        #expect(PropertyCatalog.itemFamily(for: F.file("a.txt", kind: .archiveEntry)) == .archiveEntry)
        #expect(PropertyCatalog.itemFamily(for: F.file("NAS", kind: .virtual), in: .network) == .networkHost)
    }

    @Test func propertyListsOfAppendixC() {
        let any = PropertyCatalog.properties(for: .otherFile)
        #expect(any.infoTip == [.type, .size, .dateModified])
        #expect(any.tiles == [.type, .size])
        #expect(any.contentLeft == [.type] && any.contentRight == [.dateModified, .size])
        #expect(any.detailsPane.first { $0.section == .general }?.keys == [.type, .size, .folderPath, .dateModified, .dateCreated, .tags, .comments])
        let image = PropertyCatalog.properties(for: .image)
        #expect(image.infoTip == [.type, .dimensions, .size])
        #expect(image.detailsPaneKeys.contains(.cameraModel) && image.detailsPaneKeys.contains(.whereFrom))
        #expect(image.contentRight == [.dateTaken, .size])
        let audio = PropertyCatalog.properties(for: .audio)
        #expect(audio.infoTip == [.artist, .album, .duration] && audio.tiles == [.artist, .album])
        #expect(PropertyCatalog.properties(for: .volume).infoTip == [.freeSpace, .totalSize])
        #expect(PropertyCatalog.properties(for: .trashItem).tiles == [.originalLocation, .dateDeleted])
        #expect(PropertyCatalog.properties(for: .mail).infoTip == [.from, .subject, .dateSent])
        for family in Family.allCases {
            for key in PropertyCatalog.properties(for: family).detailsPaneKeys { #expect(PropertyCatalog.contains(key), "\(family): \(key)") }
        }
    }
}
