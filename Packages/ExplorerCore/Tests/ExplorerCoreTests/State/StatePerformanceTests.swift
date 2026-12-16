import Foundation
import Testing
@testable import ExplorerCore

/// Performance checks of the state layer. They run in Debug builds, so every limit is a
/// generous multiple (×4 or more) of what Release needs; they guard against accidental
/// quadratic behaviour, not against small regressions.
struct StatePerformanceTests {
    private func measure(_ body: () -> Void) -> Duration {
        let clock = ContinuousClock()
        let start = clock.now
        body()
        return clock.now - start
    }

    /// Resolving a folder's view with 10,000 remembered folders (the default LRU bound) happens
    /// on every navigation; it must stay far below the 150 ms first-rows budget (§4.9). Debug
    /// limit: 1,000 resolutions in 2 s (≈ 2 ms each, ×4 the Release target of 0.5 ms).
    @Test func resolvingWithTenThousandRecords() throws {
        var records = ViewSettingsResolver.Records()
        let preset = try #require(FolderTemplates.builtInPreset(for: .generalItems))
        for index in 0..<10_000 {
            let key = ViewSettingsResolver.FolderKey(volume: "VOL", fileID: UInt64(index), path: "/Volumes/Data/folder\(index)")
            let context = ViewSettingsResolver.Context(key: key, detectedTemplate: .generalItems)
            var settings = ViewSettings(template: .generalItems, folderTypeSource: .detected, preset: preset)
            settings.layout = index.isMultiple(of: 2) ? .list : .details
            records.record(settings, for: context, basePreset: preset, rememberFolderViews: true, limit: 10_000, date: Date(timeIntervalSince1970: Double(index)))
        }
        #expect(records.folderCount == 10_000)
        let elapsed = measure {
            for index in stride(from: 0, to: 10_000, by: 10) {
                let key = ViewSettingsResolver.FolderKey(volume: "VOL", fileID: UInt64(index), path: "/Volumes/Data/folder\(index)")
                _ = ViewSettingsResolver.resolve(.init(key: key, detectedTemplate: .generalItems), records: records, rememberFolderViews: true, vetoes: .init())
            }
        }
        #expect(elapsed < .seconds(2), "\(elapsed)")
    }

    /// Typed settings reads happen constantly (sorting reads `view.keepFoldersOnTop`, views read
    /// flags per redraw). Debug limit: 100,000 reads in 2 s.
    @Test func typedSettingsReads() {
        var settings = AppSettings()
        settings.view.showHiddenItems = true
        let elapsed = measure {
            var count = 0
            for _ in 0..<50_000 {
                if settings.view.showHiddenItems { count += 1 }
                if settings.view.keepFoldersOnTop { count += 1 }
            }
            #expect(count == 100_000)
        }
        #expect(elapsed < .seconds(2), "\(elapsed)")
    }

    /// The history cap keeps pushes O(1) amortized: 10,000 pushes in 1 s (Debug).
    @Test func historyPushes() {
        var history = NavigationHistory(location: .home)
        let elapsed = measure {
            for index in 0..<10_000 {
                history.push(.folder(URL(filePath: "/f\(index)", directoryHint: .isDirectory)))
            }
        }
        #expect(history.back.count == NavigationHistory.defaultLimit)
        #expect(elapsed < .seconds(1), "\(elapsed)")
    }

    /// Settings key paths work as SwiftUI binding paths (the typed key is Hashable).
    @Test func settingsKeyPaths() {
        var settings = AppSettings()
        let path = \AppSettings.[AppSettings.Keys.viewShowHiddenItems]
        settings[keyPath: path] = true
        #expect(settings.view.showHiddenItems)
        let nested = \AppSettings.view.showHiddenItems
        settings[keyPath: nested] = false
        #expect(settings[AppSettings.Keys.viewShowHiddenItems] == false)
        #expect(AppSettings.Keys.viewShowHiddenItems == SettingKey<Bool>("view.showHiddenItems", default: true), "keys compare by name")
    }
}
