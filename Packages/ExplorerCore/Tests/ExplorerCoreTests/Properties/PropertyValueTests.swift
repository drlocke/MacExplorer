import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerCore

struct PropertyValueTests {
    private typealias F = CoreModelFixtures
    private let collation = NaturalCompare(locale: CoreModelFixtures.enUS)

    private func order(_ lhs: PropertyValue, _ rhs: PropertyValue, _ type: PropertyValueType? = nil) -> ComparisonResult {
        PropertyValue.compare(lhs, rhs, valueType: type, collation: collation)
    }

    @Test func missingValuesAreGreaterThanEveryPresentValue() {
        #expect(order(.none, .integer(5)) == .orderedDescending)
        #expect(order(.string("a"), .none) == .orderedAscending)
        #expect(order(.none, .none) == .orderedSame)
        #expect(order(.string(""), .string("a")) == .orderedDescending)
        #expect(order(.strings([]), .strings(["x"])) == .orderedDescending)
        #expect(order(.rating(0), .rating(1)) == .orderedDescending)
        #expect(PropertyValue.rating(0).isMissing && PropertyValue.none.isMissing && !PropertyValue.bool(false).isMissing)
    }

    @Test func typedComparisons() {
        #expect(order(.string("file2"), .string("file10")) == .orderedAscending)
        #expect(order(.integer(3), .number(2.5)) == .orderedDescending)
        #expect(order(.size(10), .size(20)) == .orderedAscending)
        #expect(order(.date(F.date(2026, 1, 1)), .date(F.date(2025, 1, 1))) == .orderedDescending)
        #expect(order(.duration(60), .duration(61)) == .orderedAscending)
        #expect(order(.bool(false), .bool(true)) == .orderedAscending)
        #expect(order(.dimensions(width: 100, height: 400), .dimensions(width: 400, height: 100)) == .orderedAscending)
        #expect(order(.dimensions(width: 300, height: 300), .dimensions(width: 400, height: 100)) == .orderedDescending)
        #expect(order(.string("9.8"), .string("10.2"), .version) == .orderedAscending)
        #expect(order(.string("/a/b/c"), .string("/a/b-c"), .path) == .orderedAscending)
        #expect(order(.string("/a/B2"), .string("/a/b10"), .path) == .orderedAscending)
        #expect(order(.string("pinned"), .string("cloudOnly"), .enumeration(.cloudStatus)) == .orderedAscending)
        #expect(order(.strings(["Zoe", "Anna"]), .strings(["Ben"])) == .orderedAscending)
        #expect(order(.strings(["Anna"]), .strings(["Anna", "Ben"])) == .orderedAscending)
    }

    @Test func computedPropertiesOfAnItem() {
        let context = PropertyValueContext(homeDirectory: F.home)
        let invoice = F.file("bill.pdf", in: F.home.appendingPathComponent("Documents/Invoices"))
        #expect(invoice.propertyValue(for: .extension) == .string(".pdf"))
        #expect(invoice.propertyValue(for: .folder, context: context) == .string("Invoices (~/Documents)"))
        #expect(invoice.propertyValue(for: .folderName, context: context) == .string("Invoices"))
        #expect(invoice.propertyValue(for: .folderPath, context: context) == .string("/Users/alex/Documents/Invoices"))
        #expect(invoice.propertyValue(for: .path, context: context) == .string("/Users/alex/Documents/Invoices/bill.pdf"))
        #expect(invoice.propertyValue(for: .location, context: context) == .string("~/Documents/Invoices"))
        let download = F.file("x.zip", in: F.home.appendingPathComponent("Downloads"))
        #expect(download.propertyValue(for: .folder, context: context) == .string("Downloads (~)"))
        #expect(F.folder("Folder").propertyValue(for: .extension) == .none)
        #expect(invoice.propertyValue(for: .uti) == .string("com.adobe.pdf"))
        #expect(invoice.propertyValue(for: .contentType) == .string("application/pdf"))
        #expect(invoice.propertyValue(for: .perceivedType) == .string("document"))
        #expect(F.file("a.png").propertyValue(for: .perceivedType) == .string("image"))
        #expect(F.file("a.zip").propertyValue(for: .perceivedType) == .string("compressed"))
        #expect(F.file("a.txt").propertyValue(for: .perceivedType) == .string("text"))
        #expect(F.folder("F").propertyValue(for: .perceivedType) == .string("unspecified"))
        #expect(F.file("m.mp4").propertyValue(for: .kind) == .strings(["movie", "video"]))
    }

    @Test func itemDateFollowsTheTypeRules() {
        let modified = F.date(2026, 5, 1), created = F.date(2026, 4, 1), taken = F.date(2024, 1, 1)
        let photo = F.file("a.jpg", modified: modified, created: created, extra: [.dateTaken: .date(taken)])
        #expect(photo.propertyValue(for: .date) == .date(taken))
        let untaken = F.file("b.jpg", modified: modified, created: created)
        #expect(untaken.propertyValue(for: .date) == .date(created))
        let movie = F.file("c.mov", modified: modified, created: created, extra: [.mediaCreated: .date(taken)])
        #expect(movie.propertyValue(for: .date) == .date(taken))
        let mail = F.file("d.eml", modified: modified, created: created, extra: [.dateSent: .date(taken)])
        #expect(mail.propertyValue(for: .date) == .date(taken))
        let document = F.file("e.txt", modified: modified, created: created)
        #expect(document.propertyValue(for: .date) == .date(modified))
    }

    @Test func extraValuesOverrideComputedOnes() {
        let item = F.file("x.txt", extra: [.name: .string("Original name"), .folder: .string("archive.zip/sub")])
        #expect(item.propertyValue(for: .name) == .string("Original name"))
        #expect(item.propertyValue(for: .folder) == .string("archive.zip/sub"))
        #expect(item.propertyValue(for: .title) == .none)
    }

    @Test func ratiosAndCloudStatus() {
        let entry = F.file("a.txt", size: 1_000, extra: [.compressedSize: .size(250)])
        #expect(entry.propertyValue(for: .compressionRatio) == .number(0.75))
        let volume = F.file("Disk", size: nil, kind: .volume, extra: [.totalSize: .size(1_000), .freeSpace: .size(420)])
        #expect(volume.propertyValue(for: .percentFull) == .number(0.58))
        #expect(F.file("c", cloud: .downloading(progress: 0.2)).propertyValue(for: .availabilityStatus) == .string("syncing"))
        #expect(F.file("c").propertyValue(for: .cloudStatus) == .none)
        let tagged = F.file("t", tags: [FinderTag(name: "Work", color: .red)])
        #expect(tagged.propertyValue(for: .tags) == .strings(["Work"]))
    }

    @Test func attributeLettersInTheFixedOrder() {
        let item = F.file("x", kind: .alias, flags: [.locked, .hidden, .compressed, .dataless, .quarantined, .hasExtendedAttributes, .excludedFromBackup], cloud: .pinned)
        #expect(item.attributeLetters == "LHCDAQXPE")
        #expect(F.file("link", kind: .symlink).attributeLetters == "S")
        #expect(F.file(".dotfile").attributeLetters == "H")
        #expect(F.file("plain").propertyValue(for: .attributes) == .none)
        #expect(F.file("fixture", flags: [.locked, .hidden, .quarantined, .hasExtendedAttributes]).attributeLetters == "LHQX")
    }
}
