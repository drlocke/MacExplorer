import Foundation
import Testing
@testable import ExplorerCore

/// Catalog integrity against Appendix B (§B.5.9): the catalog has exactly the rows of §B.2 and
/// §B.3.1 in appendix order, with the appendix types, enum cases, ranges, `†` flags and feature
/// IDs, and every default passes its own validator.
struct SettingsCatalogTests {
    struct AppendixRow: Sendable, CustomStringConvertible {
        var key: String
        var type: String
        var defaultText: String
        var featureIDs: [String]
        var description: String { key }
    }

    /// The rows of Appendix B §B.2.1…§B.2.10 and §B.3.1, parsed from the repository.
    static let appendixRows: [AppendixRow] = {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let url = root.appending(path: "docs/plan/appendix-b-settings.md")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        var rows: [AppendixRow] = []
        var inTable = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("### B.2.") || line.hasPrefix("### B.3.1") { inTable = true; continue }
            if line.hasPrefix("### B.3.2") || line.hasPrefix("## B.4") { inTable = false }
            guard inTable, line.hasPrefix("| `") else { continue }
            let cells = line.dropFirst(2).dropLast(line.hasSuffix(" |") ? 2 : 0).components(separatedBy: " | ")
            guard cells.count >= 4 else { continue }
            let key = cells[0].trimmingCharacters(in: CharacterSet(charactersIn: "` "))
            let ids = cells[cells.count - 1].split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            rows.append(AppendixRow(key: key, type: cells[1], defaultText: cells[2], featureIDs: ids))
        }
        return rows
    }()

    @Test func appendixIsReadable() {
        #expect(Self.appendixRows.count == 268)
    }

    @Test func catalogHasExactlyTheAppendixRowsInOrder() {
        #expect(AppSettings.catalog.map(\.key) == Self.appendixRows.map(\.key))
        #expect(AppSettings.catalog.count == 268)
        #expect(AppSettings.catalog.filter { !$0.isUIState }.count == 244)
        #expect(AppSettings.uiStateDescriptors.count == 24)
    }

    @Test func keysAreUniqueAndPrefixedByTheirTab() {
        let keys = AppSettings.catalog.map(\.key)
        #expect(Set(keys).count == keys.count)
        for descriptor in AppSettings.catalog {
            let prefix = String(descriptor.key.prefix { $0 != "." })
            if descriptor.isUIState {
                #expect(prefix == "ui" && descriptor.tab == nil)
            } else {
                #expect(descriptor.tab?.rawValue == prefix, "\(descriptor.key)")
            }
            #expect(descriptor.key.range(of: #"^[a-z]+(\.[a-zA-Z][A-Za-z0-9]*)+$"#, options: .regularExpression) != nil, "\(descriptor.key)")
        }
    }

    @Test(arguments: AppSettings.catalog)
    func everyDefaultPassesItsValidator(descriptor: SettingDescriptor) {
        guard !descriptor.isSystemBacked else { return }
        guard case .valid = descriptor.validate(descriptor.defaultValue) else {
            Issue.record("The default of \(descriptor.key) does not validate")
            return
        }
        for (preset, value) in descriptor.presetDefaults {
            #expect(descriptor.validate(value).usableValue != nil, "\(descriptor.key) under \(preset)")
        }
    }

    @Test(arguments: SettingsCatalogTests.appendixRows)
    func typeMatchesTheAppendix(row: AppendixRow) throws {
        let descriptor = try #require(AppSettings.descriptor(forKey: row.key))
        let type = row.type
        if type.hasPrefix("Bool") {
            #expect(descriptor.valueType == .bool, "\(row.key)")
        } else if type.hasPrefix("System") {
            #expect(descriptor.valueType == .system, "\(row.key)")
        } else if type.hasPrefix("Enum(") {
            let inner = type.dropFirst("Enum(".count).prefix { $0 != ")" }
            let cases = inner.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            if case .enumeration(let stored) = descriptor.valueType {
                #expect(stored == cases, "\(row.key)")
            } else if case .optional(.enumeration(let stored)) = descriptor.valueType {
                #expect(stored == cases && type.contains(")?"), "\(row.key)")
            } else {
                Issue.record("\(row.key) is not an enumeration")
            }
        } else if type.hasPrefix("Int") || type.hasPrefix("Double") {
            let numbers = type.replacingOccurrences(of: ",", with: "")
                .components(separatedBy: CharacterSet(charactersIn: "0123456789.").inverted)
                .compactMap(Double.init)
            #expect(numbers.count >= 2, "\(row.key)")
            let low = numbers[0], high = numbers[1]
            let optional = type.hasPrefix("Int?") || type.hasPrefix("Double?")
            switch descriptor.valueType {
            case .integer(let range) where !optional:
                #expect(Double(range.lowerBound) == low && Double(range.upperBound) == high, "\(row.key)")
            case .number(let range) where !optional:
                #expect(range.lowerBound == low && range.upperBound == high, "\(row.key)")
            case .optional(.integer(let range)) where optional:
                #expect(Double(range.lowerBound) == low && Double(range.upperBound) == high, "\(row.key)")
            case .optional(.number(let range)) where optional:
                #expect(range.lowerBound == low && range.upperBound == high, "\(row.key)")
            default:
                Issue.record("\(row.key) has type \(descriptor.valueType)")
            }
        } else if type.hasPrefix("String?") {
            guard case .optional(.string) = descriptor.valueType else { Issue.record("\(row.key)"); return }
        } else if type.hasPrefix("String") {
            guard case .string = descriptor.valueType else { Issue.record("\(row.key)"); return }
        } else if type.hasPrefix("Bookmark?") {
            #expect(descriptor.valueType == .optional(.record(.bookmark)), "\(row.key)")
        } else if type.hasPrefix("Shortcut?") {
            #expect(descriptor.valueType == .optional(.record(.globalShortcut)), "\(row.key)")
        } else if type.hasPrefix("List<") {
            guard case .list = descriptor.valueType else { Issue.record("\(row.key)"); return }
        } else if type.hasPrefix("Dictionary<") {
            guard case .dictionary = descriptor.valueType else { Issue.record("\(row.key)"); return }
        } else if type.hasPrefix("struct") {
            #expect(descriptor.valueType == .record(.createArchiveOptions), "\(row.key)")
        } else {
            Issue.record("Unhandled appendix type \(type) of \(row.key)")
        }
    }

    @Test(arguments: SettingsCatalogTests.appendixRows)
    func restoreDefaultsFlagAndFeatureIDsMatchTheAppendix(row: AppendixRow) throws {
        let descriptor = try #require(AppSettings.descriptor(forKey: row.key))
        let dagger = row.defaultText.contains("†")
        if descriptor.isUIState || descriptor.isSystemBacked {
            #expect(!descriptor.resetByRestoreDefaults, "\(row.key)")
        } else {
            #expect(descriptor.resetByRestoreDefaults == !dagger, "\(row.key)")
        }
        #expect(descriptor.featureIDs == row.featureIDs, "\(row.key)")
        #expect(!descriptor.featureIDs.isEmpty)
    }

    @Test func notResetKeysAreExactlyTheDaggerAndSystemRows() {
        let notReset = AppSettings.catalog.filter { !$0.isUIState && !$0.resetByRestoreDefaults }.map(\.key)
        #expect(Set(notReset) == [
            "general.openAtLogin", "search.nameIndex.locations", "navigation.gallery.collection",
            "integrations.git.repositories", "advanced.defaultFileManager", "advanced.driveLetters",
        ])
    }

    @Test func storageOfKeyboardRowsAndCommandBar() {
        let keyBindingRows = AppSettings.catalog.filter { $0.storage == .keyBindings }.map(\.key)
        #expect(keyBindingRows == [
            "keyboard.preset", "keyboard.returnKeyRenames", "keyboard.deleteKeyAction", "keyboard.commandYAction",
            "keyboard.optionDoubleClick", "keyboard.commandNineSelectsLastTab", "keyboard.bindingOverrides",
        ])
        #expect(AppSettings.descriptor(forKey: "keyboard.avoidVoiceOverKeys")?.storage == .settingsDocument)
        #expect(AppSettings.descriptor(forKey: "keyboard.alwaysAskOnDrop")?.storage == .settingsDocument)
        #expect(AppSettings.catalog.filter { $0.storage == .commandBarLayout }.map(\.key) == ["ui.commandBar.items"])
        #expect(Set(AppSettings.catalog.filter(\.isSystemBacked).map(\.key)) == ["general.openAtLogin", "advanced.defaultFileManager"])
    }

    @Test func presetDependentRowsHaveFinderDefaults() throws {
        let rows = AppSettings.catalog.filter { !$0.presetDefaults.isEmpty }
        #expect(rows.map(\.key) == ["keyboard.returnKeyRenames", "keyboard.deleteKeyAction", "keyboard.commandYAction", "keyboard.optionDoubleClick"])
        #expect(try #require(AppSettings.descriptor(forKey: "keyboard.deleteKeyAction")).defaultValue(forPreset: "finder") == .string("nothing"))
    }

    /// VIEW-128: the Advanced settings rows of the View tab in the Windows order of B.2.2.
    @Test func viewAdvancedSettingsKeepTheWindowsOrder() {
        let advanced = [
            "view.alwaysShowIcons", "view.compactView", "view.fileIconOnThumbnails", "view.folderTipSize", "view.fullPathInTitle",
            "view.windowPreloading", "view.showHiddenItems", "view.hideEmptyDrives", "view.showFileNameExtensions",
            "view.hideFolderMergeConflicts", "view.hideProtectedSystemFiles", "view.showDeviceIdentifiers",
            "view.colorCompressedEncrypted", "view.showInfoTips", "view.showRichPreviews", "view.showStatusBar",
            "view.itemCheckBoxes", "view.typingInList",
        ]
        let catalogOrder = AppSettings.descriptors(for: .view).map(\.key).filter { advanced.contains($0) }
        #expect(catalogOrder == advanced)
        #expect(advanced.count == 18)
    }

    @Test func descriptorsPerTabCoverTheWholeCatalog() {
        let perTab = SettingsTab.allCases.flatMap { AppSettings.descriptors(for: $0) }
        #expect(perTab.count + AppSettings.uiStateDescriptors.count == AppSettings.catalog.count)
    }

    @Test func units() {
        #expect(AppSettings.descriptor(forKey: "view.network.previewAutoLoadLimitMB")?.unit == .megabytes)
        #expect(AppSettings.descriptor(forKey: "files.trash.maxSizeGB")?.unit == .gigabytes)
        #expect(AppSettings.descriptor(forKey: "ui.detailsPane.width")?.unit == .points)
        #expect(AppSettings.descriptor(forKey: "accessibility.typeAheadDelay")?.unit == .seconds)
        #expect(AppSettings.descriptor(forKey: "advanced.viewSettingsLimit")?.unit == .folders)
        #expect(AppSettings.descriptor(forKey: "view.showHiddenItems")?.unit == nil)
    }
}
