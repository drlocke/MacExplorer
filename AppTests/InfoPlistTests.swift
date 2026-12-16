import AppKit
import ExplorerCore
import ExplorerStores
import ExplorerSystem
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import MacExplorer

extension AppE2E {
    /// The bundle's declarations (DEV-191, DEV-194, DEV-041, DEV-200, MAC-G075, MAC-G080,
    /// MAC-G081, MAC-G086, D-83).
    @Suite(.timeLimit(.minutes(2))) struct InfoPlistTests {
        let info = Bundle.main.infoDictionary ?? [:]

        @Test func declaresTheFolderDocumentTypesAsAlternateViewer() throws {
            let types = try #require(info["CFBundleDocumentTypes"] as? [[String: Any]])
            let folder = try #require(types.first { ($0["LSItemContentTypes"] as? [String])?.contains("public.folder") == true })
            #expect(folder["CFBundleTypeRole"] as? String == "Viewer")
            #expect(folder["LSHandlerRank"] as? String == "Alternate")
            #expect(Set(folder["LSItemContentTypes"] as? [String] ?? []) == ["public.folder", "public.directory", "com.apple.mount-point", "public.volume"])
        }

        /// SRCH-090: Finder smart folders and saved searches can be opened with MacExplorer;
        /// OPS-030: the Dock icon accepts dropped files without MacExplorer becoming their handler.
        @Test func declaresSavedSearchesAndDockDrops() throws {
            let types = try #require(info["CFBundleDocumentTypes"] as? [[String: Any]])
            let saved = try #require(types.first { ($0["LSItemContentTypes"] as? [String]) == ["com.apple.finder.smart-folder"] })
            #expect(saved["CFBundleTypeRole"] as? String == "Viewer")
            #expect(saved["LSHandlerRank"] as? String == "Alternate", "Finder stays the default for smart folders")
            let items = try #require(types.first { ($0["LSItemContentTypes"] as? [String]) == ["public.item"] })
            #expect(items["LSHandlerRank"] as? String == "None", "never offered as a handler, only accepts drops")
            #expect(UTType("com.apple.finder.smart-folder")?.preferredFilenameExtension?.lowercased() == "savedsearch")
        }

        @Test func declaresTheURLScheme() throws {
            let types = try #require(info["CFBundleURLTypes"] as? [[String: Any]])
            #expect(types.contains { ($0["CFBundleURLSchemes"] as? [String])?.contains("macexplorer") == true })
        }

        @Test func declaresTheFourServices() throws {
            let services = try #require(info["NSServices"] as? [[String: Any]])
            let messages = Set(services.compactMap { $0["NSMessage"] as? String })
            #expect(messages == ["openInMacExplorer", "newTabHere", "revealInMacExplorer", "searchInMacExplorer"])
            for service in services {
                let message = try #require(service["NSMessage"] as? String)
                #expect(ServicesProvider.instancesRespond(to: NSSelectorFromString(message + ":userData:error:")), "provider implements \(message)")
            }
            let search = try #require(services.first { $0["NSMessage"] as? String == "searchInMacExplorer" })
            #expect((search["NSSendTypes"] as? [String])?.contains("public.utf8-plain-text") == true)
        }

        @Test func exportsTheSettingsDocumentType() throws {
            let types = try #require(info["UTExportedTypeDeclarations"] as? [[String: Any]])
            let settings = try #require(types.first { $0["UTTypeIdentifier"] as? String == "de.macexplorer.MacExplorer.settings" })
            #expect((settings["UTTypeConformsTo"] as? [String])?.contains("public.json") == true)
            let tags = settings["UTTypeTagSpecification"] as? [String: Any]
            #expect((tags?["public.filename-extension"] as? [String]) == ["mexsettings"])
        }

        @Test func declaresEveryBrowsedBonjourServiceType() throws {
            let declared = Set(try #require(info["NSBonjourServices"] as? [String]))
            #expect(declared == Set(BonjourServiceType.allCases.map(\.rawValue)))
        }

        @Test func declaresBothLanguagesWithoutMixedLocalizations() throws {
            #expect(Set(info["CFBundleLocalizations"] as? [String] ?? []) == ["en", "de"])
            #expect(info["CFBundleDevelopmentRegion"] as? String == "en")
            #expect(info["CFBundleAllowMixedLocalizations"] == nil)
            #expect(info["NSApplicationCrashOnExceptions"] as? Bool == true)
            #expect(Bundle.main.bundleIdentifier == "de.macexplorer.MacExplorer")
        }

        /// D-83: every identifier uses the de.macexplorer prefix; D-62, D-90: no copyright holder
        /// is invented.
        @Test func identifiersUseTheProjectPrefix() throws {
            #expect(Bundle.main.bundleIdentifier == "de.macexplorer.MacExplorer")
            #expect(Bundle(for: InfoPlistBundleMarker.self).bundleIdentifier == "de.macexplorer.MacExplorerTests")
            #expect(Log.subsystem == "de.macexplorer")
            #expect(SettingsTransfer.typeIdentifier == "de.macexplorer.MacExplorer.settings")
            #expect(info["NSHumanReadableCopyright"] == nil)
            let identifiers = [Bundle.main.bundleIdentifier, Log.subsystem, SettingsTransfer.typeIdentifier].compactMap { $0 }
            #expect(identifiers.allSatisfy { $0.hasPrefix("de.macexplorer") })
        }

        @Test func usageDescriptionsAreLocalizedInGerman() throws {
            let keys = ["NSDesktopFolderUsageDescription", "NSDocumentsFolderUsageDescription", "NSDownloadsFolderUsageDescription",
                        "NSRemovableVolumesUsageDescription", "NSNetworkVolumesUsageDescription", "NSLocalNetworkUsageDescription",
                        "NSAppleEventsUsageDescription", "NSFileProviderDomainUsageDescription"]
            let german = try strings(table: "InfoPlist", language: "de")
            let english = try strings(table: "InfoPlist", language: "en")
            for key in keys {
                let de = try #require(german[key], "de \(key)")
                let en = try #require(english[key], "en \(key)")
                #expect(!de.isEmpty && de != en, "\(key) is translated")
            }
            #expect(german["CFBundleDisplayName"] == "MacExplorer")
        }

        /// Launch Services shows the type names of the declared document and exported types
        /// through InfoPlist.strings, keyed by their English value (MAC-G075, MAC-G080).
        @Test func typeNamesAreLocalizedInGerman() throws {
            let german = try strings(table: "InfoPlist", language: "de")
            let types = try #require(info["UTExportedTypeDeclarations"] as? [[String: Any]])
            let settings = try #require(types.first { $0["UTTypeIdentifier"] as? String == "de.macexplorer.MacExplorer.settings" })
            let description = try #require(settings["UTTypeDescription"] as? String)
            #expect(german[description] == "MacExplorer-Einstellungen")
            let documents = try #require(info["CFBundleDocumentTypes"] as? [[String: Any]])
            for name in documents.compactMap({ $0["CFBundleTypeName"] as? String }) {
                #expect(german[name] != nil && german[name] != name, "\(name) is translated")
            }
        }

        @Test func serviceTitlesAreLocalized() throws {
            let german = try strings(table: "ServicesMenu", language: "de")
            #expect(german["Open in MacExplorer"] == "In MacExplorer öffnen")
            #expect(german["New MacExplorer Tab Here"] == "Neuer MacExplorer-Tab hier")
            #expect(german["Reveal in MacExplorer"] == "In MacExplorer zeigen")
            #expect(german["Search in MacExplorer"] == "In MacExplorer suchen")
            let english = try strings(table: "ServicesMenu", language: "en")
            #expect(english["Open in MacExplorer"] == "Open in MacExplorer")
        }

        /// The compiled strings table of a language in the app bundle.
        private func strings(table: String, language: String) throws -> [String: String] {
            let path = try #require(Bundle.main.path(forResource: table, ofType: "strings", inDirectory: nil, forLocalization: language),
                                    "\(language).lproj/\(table).strings exists")
            let dictionary = try #require(NSDictionary(contentsOfFile: path) as? [String: String])
            return dictionary
        }
    }
}

/// A class of the test bundle (its bundle identifier).
private final class InfoPlistBundleMarker {}
