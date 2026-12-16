import Foundation
import Testing
@testable import ExplorerCore

/// Batch Rename rules and preview (OPS-094).
@Suite("Rename plan")
struct RenamePlanTests {
    typealias Plan = RenamePlan

    static let photos = ["IMG_0001.jpg", "IMG_0002.jpg", "IMG_0003.JPG"].map { RenamePlan.Item(name: $0) }

    func names(_ plan: Plan, _ items: [RenamePlan.Item], taken: Set<String> = []) -> [String] {
        plan.preview(items: items, isTaken: { taken.contains($0) }).rows.map(\.proposed)
    }

    @Test func replaceText() {
        let plan = Plan(rules: [.replaceText(.init(find: "IMG", replacement: "Photo"))])
        #expect(names(plan, Self.photos) == ["Photo_0001.jpg", "Photo_0002.jpg", "Photo_0003.JPG"])
        let caseSensitive = Plan(rules: [.replaceText(.init(find: "img", replacement: "Photo", isCaseSensitive: true))])
        #expect(names(caseSensitive, Self.photos) == ["IMG_0001.jpg", "IMG_0002.jpg", "IMG_0003.JPG"])
        let first = Plan(rules: [.replaceText(.init(find: "0", replacement: "X", replacesAllOccurrences: false))])
        #expect(names(first, [.init(name: "a0b0.txt")]) == ["aXb0.txt"])
        let all = Plan(rules: [.replaceText(.init(find: "0", replacement: "X"))])
        #expect(names(all, [.init(name: "a0b0.txt")]) == ["aXbX.txt"])
        let extensionOnly = Plan(rules: [.replaceText(.init(find: "jpg", replacement: "jpeg", target: .pathExtension))])
        #expect(names(extensionOnly, [.init(name: "jpg.jpg")]) == ["jpg.jpeg"])
        let whole = Plan(rules: [.replaceText(.init(find: ".", replacement: "-", target: .wholeName))])
        #expect(names(whole, [.init(name: "a.b.c")]) == ["a-b-c"])
        #expect(names(Plan(rules: [.replaceText(.init(find: "", replacement: "x"))]), [.init(name: "a.txt")]) == ["a.txt"])
    }

    @Test func regularExpressions() {
        let plan = Plan(rules: [.replaceText(.init(find: #"IMG_(\d+)"#, replacement: "Photo $1", usesRegularExpression: true))])
        #expect(names(plan, Self.photos) == ["Photo 0001.jpg", "Photo 0002.jpg", "Photo 0003.JPG"])
        let firstOnly = Plan(rules: [.replaceText(.init(find: #"\d"#, replacement: "#", usesRegularExpression: true, replacesAllOccurrences: false))])
        #expect(names(firstOnly, [.init(name: "a12.txt")]) == ["a#2.txt"])
        let insensitive = Plan(rules: [.replaceText(.init(find: "^img", replacement: "pic", usesRegularExpression: true))])
        #expect(names(insensitive, Self.photos).first == "pic_0001.jpg")
        let broken = Plan(rules: [.replaceText(.init(find: "(", replacement: "x", usesRegularExpression: true))])
        let preview = broken.preview(items: Self.photos)
        #expect(preview.rows.allSatisfy { $0.issues == [.invalidPattern] })
        #expect(!preview.canRename)
    }

    @Test func addText() {
        #expect(names(Plan(rules: [.addText(.init(text: "2024 ", position: .beforeName))]), [.init(name: "a.txt")]) == ["2024 a.txt"])
        #expect(names(Plan(rules: [.addText(.init(text: " final", position: .afterName))]), [.init(name: "a.txt")]) == ["a final.txt"])
        #expect(names(Plan(rules: [.addText(.init(text: "-x"))]), [.init(name: "Folder.v2", isFolder: true)]) == ["Folder.v2-x"])
    }

    @Test func formatWithIndex() {
        let plan = Plan(rules: [.format(.init(style: .nameAndIndex, customText: "Name", startNumber: 5, minimumDigits: 3))])
        #expect(names(plan, Self.photos) == ["Name 005.jpg", "Name 006.jpg", "Name 007.JPG"])
        let before = Plan(rules: [.format(.init(style: .nameAndIndex, customText: "Trip", position: .beforeName, startNumber: 1, separator: "-"))])
        #expect(names(before, Self.photos) == ["1-Trip.jpg", "2-Trip.jpg", "3-Trip.JPG"])
        let counter = Plan(rules: [.format(.init(style: .nameAndCounter, customText: "Scan", startNumber: 1))])
        #expect(names(counter, Self.photos) == ["Scan 00001.jpg", "Scan 00002.jpg", "Scan 00003.JPG"])
        let keepBase = Plan(rules: [.format(.init(style: .nameAndIndex, customText: "", startNumber: 1))])
        #expect(names(keepBase, [.init(name: "a.txt")]) == ["a 1.txt"])
        #expect(RenamePlan.padded(-5, digits: 3) == "-005")
    }

    @Test func formatWithDate() {
        let calendar = LanguageFixtures.germanCalendar
        let date = LanguageFixtures.date(2026, 9, 23, 10, 5, calendar: calendar)
        let item = RenamePlan.Item(name: "a.jpg", date: date)
        let plan = Plan(rules: [.format(.init(style: .nameAndDate, customText: "Trip", dateFormat: "yyyy-MM-dd"))])
        #expect(plan.preview(items: [item], timeZone: calendar.timeZone).rows.map(\.proposed) == ["Trip 2026-09-23.jpg"])
        let withTime = Plan(rules: [.format(.init(style: .nameAndDate, customText: "Trip", dateFormat: "HH:mm"))])
        let preview = withTime.preview(items: [item], timeZone: calendar.timeZone)
        #expect(preview.rows.map(\.proposed) == ["Trip 10:05.jpg"])
        #expect(preview.rows.first?.issues == [.invalidName([.generatedNameContainsColon("Trip 10:05.jpg")])])
        #expect(!preview.canRename)
        let noDate = Plan(rules: [.format(.init(style: .nameAndDate, customText: "Trip"))])
        #expect(noDate.preview(items: [.init(name: "a.jpg")]).rows.map(\.proposed) == ["Trip.jpg"])
    }

    @Test func caseChanges() {
        let items = [RenamePlan.Item(name: "annual REPORT.TXT")]
        #expect(names(Plan(rules: [.changeCase(.init(mode: .lowercase))]), items) == ["annual report.TXT"])
        #expect(names(Plan(rules: [.changeCase(.init(mode: .uppercase))]), items) == ["ANNUAL REPORT.TXT"])
        #expect(names(Plan(rules: [.changeCase(.init(mode: .titleCase))]), items) == ["Annual Report.TXT"])
        #expect(names(Plan(rules: [.changeCase(.init(mode: .sentenceCase))]), items) == ["Annual report.TXT"])
        #expect(names(Plan(rules: [.changeCase(.init(mode: .lowercase, target: .pathExtension))]), items) == ["annual REPORT.txt"])
        #expect(names(Plan(rules: [.changeCase(.init(mode: .lowercase, target: .wholeName))]), items) == ["annual report.txt"])
    }

    @Test func rulesApplyInOrder() {
        let plan = Plan(rules: [
            .replaceText(.init(find: "IMG_", replacement: "")),
            .addText(.init(text: "Photo ", position: .beforeName)),
            .changeCase(.init(mode: .uppercase)),
        ])
        #expect(names(plan, Self.photos) == ["PHOTO 0001.jpg", "PHOTO 0002.jpg", "PHOTO 0003.JPG"])
    }

    @Test func duplicatesAndConflicts() {
        let plan = Plan(rules: [.replaceText(.init(find: #"\d+"#, replacement: "", usesRegularExpression: true))])
        let preview = plan.preview(items: [.init(name: "a1.txt"), .init(name: "a2.txt"), .init(name: "b3.txt")], isTaken: { $0 == "b.txt" })
        #expect(preview.rows.map(\.proposed) == ["a.txt", "a.txt", "b.txt"])
        #expect(preview.rows[0].issues == [.duplicateInBatch])
        #expect(preview.rows[1].issues == [.duplicateInBatch])
        #expect(preview.rows[2].issues == [.conflictsWithExistingItem])
        #expect(!preview.canRename)
        let caseOnly = Plan(rules: [.changeCase(.init(mode: .lowercase))]).preview(items: [.init(name: "A.txt"), .init(name: "a.TXT")])
        #expect(caseOnly.rows.map(\.proposed) == ["a.txt", "a.TXT"])
        #expect(caseOnly.rows[0].issues == [.duplicateInBatch])
        #expect(!caseOnly.canRename)
        let sensitive = Plan(rules: [.changeCase(.init(mode: .lowercase))]).preview(items: [.init(name: "A.txt"), .init(name: "a.TXT")], nameRules: .forFileSystem("apfs", isCaseSensitive: true))
        #expect(sensitive.canRename)
    }

    @Test func swappingNamesInsideTheBatchIsAllowed() {
        let plan = Plan(rules: [.replaceText(.init(find: "1", replacement: "2")), .replaceText(.init(find: "x", replacement: "1"))])
        let preview = plan.preview(items: [.init(name: "file1.txt"), .init(name: "filex.txt")], isTaken: { _ in false })
        #expect(preview.rows.map(\.proposed) == ["file2.txt", "file1.txt"])
        #expect(preview.canRename)
    }

    @Test func invalidNamesAndUnchangedRows() {
        let plan = Plan(rules: [.addText(.init(text: "?"))])
        let windows = plan.preview(items: [.init(name: "a.txt")], nameRules: .exfat)
        #expect(windows.rows.first?.issues == [.invalidName([.invalidCharacters(["?"])])])
        let unchanged = Plan(rules: [.replaceText(.init(find: "zzz", replacement: "y"))]).preview(items: Self.photos)
        #expect(unchanged.rows.allSatisfy { !$0.isChanged && $0.isValid })
        #expect(!unchanged.canRename)
        let valid = Plan(rules: [.addText(.init(text: " x"))]).preview(items: Self.photos)
        #expect(valid.canRename)
    }

    @Test func rulesAreCodable() throws {
        let plan = Plan(rules: [
            .replaceText(.init(find: "a", replacement: "b", isCaseSensitive: true, usesRegularExpression: true, replacesAllOccurrences: false, target: .wholeName)),
            .addText(.init(text: "x", position: .beforeName)),
            .format(.init(style: .nameAndDate, customText: "n", position: .beforeName, startNumber: 3, minimumDigits: 4, separator: "_", dateFormat: "yyyy")),
            .changeCase(.init(mode: .titleCase, target: .pathExtension)),
        ])
        let data = try JSONEncoder().encode(plan)
        #expect(try JSONDecoder().decode(RenamePlan.self, from: data) == plan)
    }

    @Test func windowsMultipleRename() {
        LocalizationOverride.withLanguage("en") {
            let items = [RenamePlan.Item(name: "a.jpg"), .init(name: "b.png"), .init(name: "c.jpg")]
            let preview = RenamePlan.multipleRenamePreview(typedName: "Page", focusedItemName: "a.jpg", items: items, showsExtensions: false)
            #expect(preview.rows.map(\.proposed) == ["Page (1).jpg", "Page (2).png", "Page (3).jpg"])
            #expect(preview.canRename)
            let windows = RenamePlan.multipleRenamePreview(typedName: "Page?", focusedItemName: "a.jpg", items: items, showsExtensions: false, nameRules: .exfat)
            #expect(!windows.canRename)
            let taken = RenamePlan.multipleRenamePreview(typedName: "Page", focusedItemName: "a.jpg", items: [.init(name: "a.jpg")], showsExtensions: false, isTaken: { $0 == "Page (1).jpg" })
            #expect(taken.rows.map(\.proposed) == ["Page (2).jpg"])
        }
    }
}
