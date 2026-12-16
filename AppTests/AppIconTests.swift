import AppKit
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The app icon is the Icon Composer document `App/Resources/AppIcon.icon`, compiled by actool
    /// into `Assets.car` (Liquid Glass light, dark, tinted and clear appearances) plus the small
    /// `AppIcon.icns` fallback.
    @Suite(.timeLimit(.minutes(1))) struct AppIconTests {
        private var resources: URL {
            get throws { try #require(Bundle.main.resourceURL) }
        }

        @Test func bundleDeclaresTheCompiledIcon() throws {
            let info = Bundle.main.infoDictionary ?? [:]
            #expect(info["CFBundleIconName"] as? String == "AppIcon")
            #expect(info["CFBundleIconFile"] as? String == "AppIcon")
            let fileManager = FileManager.default
            #expect(fileManager.fileExists(atPath: try resources.appendingPathComponent("Assets.car").path))
            #expect(fileManager.fileExists(atPath: try resources.appendingPathComponent("AppIcon.icns").path))
            // The source document is compiled, never copied into the bundle as a folder.
            #expect(!fileManager.fileExists(atPath: try resources.appendingPathComponent("AppIcon.icon").path))
        }

        @Test func systemRendersTheIconUpToLargeSizes() throws {
            let icon = NSWorkspace.shared.icon(forFile: Bundle.main.bundlePath)
            let largest = icon.representations.map(\.pixelsWide).max() ?? 0
            #expect(largest >= 1024, "the compiled icon carries large renditions (largest \(largest) px)")
            #expect(icon.representations.contains { $0.pixelsWide <= 32 }, "small renditions exist")
        }

        @Test func fallbackIconFileIsReadable() throws {
            let url = try #require(Bundle.main.url(forResource: "AppIcon", withExtension: "icns"))
            let image = try #require(NSImage(contentsOf: url))
            #expect(!image.representations.isEmpty)
        }
    }
}
