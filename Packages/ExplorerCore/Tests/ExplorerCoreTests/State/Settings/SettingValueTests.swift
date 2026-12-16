import Foundation
import Testing
@testable import ExplorerCore

struct SettingValueTests {
    @Test func jsonRoundTripKeepsTypes() throws {
        let value: SettingValue = .object([
            "b": .bool(true), "i": .int(42), "d": .double(1.5), "s": .string("x"), "n": .null,
            "a": .array([.int(1), .string("two")]), "o": .object(["nested": .bool(false)]),
        ])
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(SettingValue.self, from: data) == value)
    }

    @Test func booleansAndNumbersStayDistinct() throws {
        #expect(try JSONDecoder().decode(SettingValue.self, from: Data("true".utf8)) == .bool(true))
        #expect(try JSONDecoder().decode(SettingValue.self, from: Data("1".utf8)) == .int(1))
        #expect(try JSONDecoder().decode(SettingValue.self, from: Data("1.25".utf8)) == .double(1.25))
    }

    @Test func numericConversions() {
        #expect(SettingValue.double(3.0).intValue == 3)
        #expect(SettingValue.double(3.5).intValue == nil)
        #expect(SettingValue.double(.infinity).doubleValue == nil)
        #expect(SettingValue.int(4).doubleValue == 4)
        #expect(SettingValue.string("4").intValue == nil)
        #expect(Int(settingValue: .bool(true)) == nil)
        #expect(Bool(settingValue: .int(1)) == nil)
    }

    @Test func propertyListConversion() {
        #expect(SettingValue(propertyList: NSNumber(value: true)) == .bool(true))
        #expect(SettingValue(propertyList: NSNumber(value: 7)) == .int(7))
        #expect(SettingValue(propertyList: NSNumber(value: 2.5)) == .double(2.5))
        #expect(SettingValue(propertyList: NSNumber(value: 3.0)) == .int(3))
        #expect(SettingValue(propertyList: "text") == .string("text"))
        #expect(SettingValue(propertyList: ["a", NSNumber(value: 1)] as [Any]) == .array([.string("a"), .int(1)]))
        #expect(SettingValue(propertyList: ["k": NSNumber(value: false)] as [String: Any]) == .object(["k": .bool(false)]))
        #expect(SettingValue(propertyList: Data([1, 2])) == .string("AQI="))
        #expect(SettingValue(propertyList: NSObject()) == nil)
    }

    @Test func typedConversions() {
        #expect([String](settingValue: .array([.string("a"), .string("b")])) == ["a", "b"])
        #expect([String](settingValue: .array([.string("a"), .int(1)])) == nil)
        #expect([String: Int](settingValue: .object(["a": .int(1)])) == ["a": 1])
        #expect(Int?(settingValue: .null) == .some(nil))
        #expect(Int?(settingValue: .int(2)) == .some(2))
        #expect(Int?(settingValue: .string("x")) == nil)
        #expect(AppSettings.SizeUnits(settingValue: .string("decimal")) == .decimal)
        #expect(AppSettings.SizeUnits(settingValue: .string("metric")) == nil)
        #expect(CommandID(settingValue: .string("")) == nil)
        #expect(CommandID.editCut.settingValue == .string("edit.cut"))
    }

    @Test func recordsEncodeAsObjects() throws {
        let section = AppSettings.HomeSection(id: .recent, visible: false)
        #expect(section.settingValue == .object(["id": .string("recent"), "visible": .bool(false)]))
        #expect(AppSettings.HomeSection(settingValue: section.settingValue) == section)
        #expect(AppSettings.HomeSection(settingValue: .string("recent")) == nil)
        let shortcut = AppSettings.GlobalShortcut.defaultOpenWindow
        #expect(shortcut.settingValue == .object(["keyCode": .int(14), "modifiers": .array([.string("opt"), .string("cmd")]), "key": .string("e")]))
        let bookmark = StoredBookmark(data: Data([0xFF]), path: "/x")
        #expect(StoredBookmark(settingValue: bookmark.settingValue) == bookmark)
    }

    @Test func storedBookmarkPaths() {
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        #expect(StoredBookmark.path("~/Pictures").expandedPath(homeDirectory: home) == "/Users/alex/Pictures")
        #expect(StoredBookmark.path("~").expandedPath(homeDirectory: home) == "/Users/alex")
        #expect(StoredBookmark.path("/Volumes/X").expandedPath(homeDirectory: home) == "/Volumes/X")
        #expect(StoredBookmark.path("~alex/x").isHomeRelative == false)
        #expect(!StoredBookmark.path("/a").hasBookmarkData)
        #expect(StoredBookmark.path("~/Desktop").fallbackURL(homeDirectory: home).path == "/Users/alex/Desktop")
    }

    @Test func descriptorValidationShapes() {
        #expect(SettingDescriptor.validate(.string("https://x.example/?q=%@"), as: .string(.urlTemplate)) == .valid(.string("https://x.example/?q=%@")))
        #expect(SettingDescriptor.validate(.string("ftp://x.example/%@"), as: .string(.urlTemplate)) == .invalid)
        #expect(SettingDescriptor.validate(.string("C"), as: .string(.driveLetter)) != .invalid)
        #expect(SettingDescriptor.validate(.string("c"), as: .string(.driveLetter)) == .invalid)
        #expect(SettingDescriptor.validate(.string("startup"), as: .string(.volumeUUID)) != .invalid)
        #expect(SettingDescriptor.validate(.string("disk1"), as: .string(.volumeUUID)) == .invalid)
        #expect(SettingDescriptor.validate(.null, as: .optional(.bool)) == .valid(.null))
        #expect(SettingDescriptor.validate(.int(3), as: .number(0...10)) == .valid(.double(3)))
        #expect(SettingDescriptor.validate(.object(["x": .int(1)]), as: .dictionary(keys: .enumeration(["y"]), values: .integer(0...5))) == .adjusted(.object([:])))
        #expect(SettingDescriptor.validate(.int(1), as: .system) == .invalid)
    }
}
