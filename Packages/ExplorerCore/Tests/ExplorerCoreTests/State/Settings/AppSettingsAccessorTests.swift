import Foundation
import Testing
@testable import ExplorerCore

/// Every typed accessor reads exactly its own key (key paths ↔ Appendix B keys).
struct AppSettingsAccessorTests {
    @Test func everyStoredCatalogKeyHasAnAccessor() {
        let stored = AppSettings.catalog.filter { !$0.isSystemBacked }.map(\.key)
        #expect(Self.accessorKeys == stored)
    }

    @Test func accessorsReturnTheDefaults() {
        let settings = AppSettings()
        let values = Self.accessorValues(settings)
        for key in Self.accessorKeys {
            #expect(values[key] == settings.resolvedValue(forKey: key), "\(key)")
        }
    }

    @Test(arguments: AppSettingsAccessorTests.accessorKeys)
    func accessorReadsItsOwnKey(key: String) throws {
        let descriptor = try #require(AppSettings.descriptor(forKey: key))
        let value = try #require(Self.sampleValue(for: descriptor.valueType, default: descriptor.defaultValue), "no sample for \(key)")
        var settings = AppSettings()
        let stored = settings.setStoredValue(value, forKey: key)
        #expect(stored, "\(key)")
        let defaults = Self.accessorValues(AppSettings())
        let changed = Self.accessorValues(settings)
        #expect(changed[key] == settings.resolvedValue(forKey: key), "\(key)")
        let differing = Self.accessorKeys.filter { changed[$0] != defaults[$0] }
        if key == "keyboard.preset" {
            // The preset also changes the preset-dependent defaults (§B.2.7).
            #expect(Set(differing) == ["keyboard.preset", "keyboard.returnKeyRenames", "keyboard.deleteKeyAction", "keyboard.commandYAction", "keyboard.optionDoubleClick"])
        } else {
            #expect(differing == [key], "\(key)")
        }
    }

    /// A valid value that differs from the default.
    static func sampleValue(for type: SettingValueType, default defaultValue: SettingValue) -> SettingValue? {
        switch type {
        case .system: return nil
        case .bool: return .bool(!(defaultValue.boolValue ?? false))
        case .enumeration(let cases): return cases.first { $0 != defaultValue.stringValue }.map(SettingValue.string)
        case .integer(let range): return .int(defaultValue.intValue == range.upperBound ? range.lowerBound : range.upperBound)
        case .number(let range): return .double(defaultValue.doubleValue == range.upperBound ? range.lowerBound : range.upperBound)
        case .string(let kind): return .string(sampleString(kind, avoiding: defaultValue.stringValue))
        case .optional(let wrapped): return sampleValue(for: wrapped, default: .null)
        case .list(let element):
            guard let item = sampleValue(for: element, default: .null) else { return nil }
            return defaultValue == .array([item]) ? .array([]) : .array([item])
        case .dictionary(let keys, let values):
            let key: String
            switch keys {
            case .enumeration(let cases): key = cases[0]
            case .strings(let kind): key = sampleString(kind, avoiding: nil)
            }
            let current = defaultValue.objectValue?[key] ?? .null
            guard let value = sampleValue(for: values, default: current) else { return nil }
            return .object([key: value])
        case .record(let kind):
            switch kind {
            case .homeSection: return AppSettings.HomeSection(id: .shared, visible: false).settingValue
            case .createArchiveOptions: return AppSettings.CreateArchiveOptions(format: .tarPax, level: 0).settingValue
            case .renameRule: return .object(["kind": .string("replace"), "find": .string("a")])
            case .globalShortcut:
                let candidate = AppSettings.GlobalShortcut.suggestedSearch.settingValue
                return candidate == defaultValue ? AppSettings.GlobalShortcut.defaultOpenWindow.settingValue : candidate
            case .bookmark: return StoredBookmark(data: Data([7]), path: "/Volumes/Archive").settingValue
            }
        }
    }

    static func sampleString(_ kind: SettingStringKind, avoiding current: String?) -> String {
        let candidates: [String] = switch kind {
        case .text: ["sample text", "other text"]
        case .soundIdentifier: ["Glass", "Ping"]
        case .urlTemplate: ["https://duckduckgo.com/?q=%@", "https://www.bing.com/search?q=%@"]
        case .bundleIdentifier: ["com.googlecode.iterm2", "com.apple.TextEdit"]
        case .commandID: ["edit.cut", "edit.copy"]
        case .volumeUUID: ["8C2B1A70-1C1B-4B6C-9F0E-6C1B7F0A1D11", "0F7E0B2E-51C5-4A0C-8C0B-6E4B1C1F2A33"]
        case .typeIdentifier: ["public.html", "public.json"]
        case .driveLetter: ["D", "E"]
        case .propertyKey: ["type", "size"]
        }
        return candidates.first { $0 != current } ?? candidates[0]
    }
}
