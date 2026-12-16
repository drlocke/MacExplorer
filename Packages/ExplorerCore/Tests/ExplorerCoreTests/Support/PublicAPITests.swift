import ExplorerCore
import Foundation
import Testing

/// Core API that other packages build on, compiled without `@testable` so that an `internal`
/// declaration fails the build (cross-package contracts of OPS-083, NAV-151, TABS-G8, MENUS-G14,
/// DEV-110, DEV-162, MAC-G052, SRCH-110).
struct PublicAPITests {
    /// OPS-083: the Model builds its resolver from the active preset with the preset-linked
    /// settings; with `keyboard.returnKeyRenames` on, ↩ renames in the Windows preset.
    @Test func linkedSettingsShapeTheEffectiveBindings() {
        var settings = AppSettings()
        settings[AppSettings.Keys.keyboardReturnKeyRenames] = true
        let linked = KeyBindingPreset.LinkedSettings(settings: settings)
        #expect(linked.returnKeyRenames)
        let overrides = KeyBindingPreset.windows.applying(linked, to: [:])
        let resolver = EffectiveShortcutResolver(preset: .windows, overrides: overrides)
        #expect(resolver.command(for: KeyChord(.return), focus: .itemList) == .fileRename)
        #expect(resolver.command(for: KeyChord(.return), focus: .browser) == .fileRename)
        let windows = EffectiveShortcutResolver(preset: .windows, overrides: KeyBindingPreset.windows.applying(KeyBindingPreset.windows.linkedSettingDefaults, to: [:]))
        #expect(windows.command(for: KeyChord(.return), focus: .itemList) == .fileOpen)
    }

    @Test func crossPackageContractsArePublic() {
        // NAV-151
        let access = PrivacyProtectedLocations.BackgroundAccess(hasFullDiskAccess: false, openedRoots: ["/Users/alex/Desktop"])
        #expect(access.allows("/Users/alex/Desktop/a", homeDirectory: "/Users/alex"))
        #expect(!access.allows("/Users/alex/Documents/a", homeDirectory: "/Users/alex"))
        // TABS-G8
        let screen = WindowPlacer.ScreenSnapshot(uuid: "A", name: "A", frame: .init(x: 0, y: 0, width: 1440, height: 900), isPrimary: true)
        let frame = WindowPlacer.Rect(x: 100, y: 100, width: 800, height: 600)
        #expect(WindowPlacer.clamp(frame, screens: [screen], minSize: .zero, screensHaveSeparateSpaces: false) == frame)
        // MENUS-G14
        #expect(EffectiveShortcutResolver().hiddenMenuAlternates(for: .viewZoomIn, layout: KeyboardLayoutTraits(typesEqualsWithoutShift: false)).count == 1)
        // DEV-110
        var preset = ViewSettings.Preset(layout: .largeIcons, sort: [], groupBy: .date, groupBucketKind: .day, columns: [])
        preset.groupBucketKind = .month
        #expect(preset.groupBucketKind == .month)
        // DEV-162, MAC-G052, SRCH-110, DEV-029
        #expect(CommandCatalog.contains(.fileOpenAsAdministrator) && CommandCatalog.contains(.fileGetAccessPermanently))
        #expect(ItemFlags.partialDownload.rawValue != 0)
        #expect(UndoRecord.Action.tagEdit(adding: [], removing: ["Red"]) == .removeTag("Red"))
        #expect(ContextMenuLayout.TargetKind.allCases.contains(.device))
        #expect(MenuLayout.Fact.allCases.contains(.mobileDevice))
    }
}
