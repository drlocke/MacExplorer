import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing

/// The single `_kMDItemUserTags` coding of the app (MAC-G021, MAC-G023, SEARCH-G013).
struct FinderTagCodingTests {
    @Test func entriesCarryTheLabelNumber() {
        #expect(FinderTag(name: "Work", color: .red).userTagsEntry == "Work\n6")
        #expect(FinderTag(name: "Draft").userTagsEntry == "Draft\n0")
        #expect(FinderTag(userTagsEntry: "Work\n6") == FinderTag(name: "Work", color: .red))
        #expect(FinderTag(userTagsEntry: "Plain") == FinderTag(name: "Plain"))
        #expect(FinderTag(userTagsEntry: "Unknown\n99") == FinderTag(name: "Unknown"))
        #expect(FinderTag(userTagsEntry: "Multi\nLine\n2") == FinderTag(name: "Multi\nLine", color: .green))
        // A suffix that is not a number belongs to the name.
        #expect(FinderTag(userTagsEntry: "Odd\nx") == FinderTag(name: "Odd\nx"))
        #expect(FinderTag(userTagsEntry: "Trailing\n") == FinderTag(name: "Trailing\n"))
        for color in TagColor.allCases {
            let tag = FinderTag(name: "Tag", color: color)
            #expect(FinderTag(userTagsEntry: tag.userTagsEntry) == tag)
        }
    }

    @Test func attributeValuesRoundTripAndSkipJunk() throws {
        let tags = [FinderTag(name: "Rot", color: .red), FinderTag(name: "Projekt"), FinderTag(name: "Blue", color: .blue)]
        let data = FinderTag.userTagsAttribute(for: tags)
        #expect(FinderTag.tags(fromUserTagsAttribute: data) == tags)
        let format = try #require(try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String])
        #expect(format == ["Rot\n6", "Projekt\n0", "Blue\n4"])
        #expect(FinderTag.tags(fromUserTagsAttribute: Data("junk".utf8)).isEmpty)
        let mixed = try PropertyListSerialization.data(fromPropertyList: ["A\n1", 7, "", "a\n2", "\n3", "B"] as [Any], format: .binary, options: 0)
        // Non-strings, empty names and repeats (compared like tag names) are skipped.
        #expect(FinderTag.tags(fromUserTagsAttribute: mixed) == [FinderTag(name: "A", color: .gray), FinderTag(name: "B")])
    }

    @Test func theAttributeNameIsFindersAndReadsBackFromDisk() throws {
        #expect(FinderTag.userTagsAttributeName == "com.apple.metadata:_kMDItemUserTags")
        let folder = try TemporaryDirectory()
        let file = try folder.createFile("Tagged.txt", contents: "x")
        let data = FinderTag.userTagsAttribute(for: [FinderTag(name: "Work", color: .orange)])
        let status = data.withUnsafeBytes { setxattr(file.path, FinderTag.userTagsAttributeName, $0.baseAddress, data.count, 0, 0) }
        #expect(status == 0)
        // Finder's own reading of the attribute sees the same names.
        var url = file
        url.removeAllCachedResourceValues()
        #expect(try url.resourceValues(forKeys: [.tagNamesKey]).tagNames == ["Work"])
    }
}
