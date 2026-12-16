import Foundation
import Testing
@testable import ExplorerCore

struct ItemSpeechFormatterTests {
    private typealias F = CoreModelFixtures
    private let speech = ItemSpeechFormatter()
    private let now = CoreModelFixtures.date(2026, 9, 26, 9)

    private func report(type: String, tag: String) -> FileItem {
        F.file("Quarterly Report.pdf", size: 2_202_010, modified: F.date(2026, 9, 25, 14, 3), type: type,
               tags: [FinderTag(name: tag, color: .red)])
    }

    private func context(_ locale: Locale, cut: Bool = true, dateFormat: DateFormatterStyle = .relative) -> ItemSpeechFormatter.Context {
        ItemSpeechFormatter.Context(isCut: cut, dateFormat: dateFormat, locale: locale, timeZone: F.berlin, now: now)
    }

    @Test func referenceExamples() {
        LocalizationOverride.withLanguage("en") {
            let label = speech.label(for: report(type: "PDF document", tag: "Red"), verbosity: .full, context: context(F.enGB))
            #expect(label == "Quarterly Report.pdf, cut, PDF document, 2.10 megabytes, modified yesterday at 14:03, tags: Red")
        }
        LocalizationOverride.withLanguage("de") {
            let label = speech.label(for: report(type: "PDF-Dokument", tag: "Rot"), verbosity: .full, context: context(F.deDE))
            #expect(label == "Quarterly Report.pdf, ausgeschnitten, PDF-Dokument, 2,10 Megabyte, geändert gestern um 14:03, Tags: Rot")
        }
    }

    @Test func absoluteDatesWithoutRelativeWords() {
        LocalizationOverride.withLanguage("en") {
            let label = speech.label(for: report(type: "PDF document", tag: "Red"), parts: [.date], context: context(F.enGB, dateFormat: .short))
            #expect(label == "modified 25 September 2026 at 14:03")
        }
        LocalizationOverride.withLanguage("de") {
            let label = speech.label(for: report(type: "PDF-Dokument", tag: "Rot"), parts: [.date], context: context(F.deDE, dateFormat: .medium))
            #expect(label == "geändert am 25. September 2026 um 14:03")
        }
    }

    @Test func verbosityLevels() {
        LocalizationOverride.withLanguage("en") {
            let item = report(type: "PDF document", tag: "Red")
            #expect(speech.label(for: item, verbosity: .brief, context: context(F.enGB)) == "Quarterly Report.pdf, cut")
            #expect(speech.label(for: item, verbosity: .standard, context: context(F.enGB)) == "Quarterly Report.pdf, cut, PDF document")
            #expect(ItemSpeechFormatter.Verbosity.full.parts.contains(.cloudStatus))
            #expect(!ItemSpeechFormatter.Verbosity.full.parts.contains(.position))
        }
    }

    @Test func statesAreAnnouncedInTheFixedOrder() {
        LocalizationOverride.withLanguage("en") {
            let link = F.file(".secret", kind: .symlink, type: "Symbolic link", flags: [.locked, .hidden])
            var ctx = context(F.enUS)
            ctx.isLinkBroken = true
            #expect(speech.label(for: link, parts: [.name, .states], context: ctx) == ".secret, cut, hidden, locked, symbolic link, original missing")
            let alias = F.file("Alias", kind: .alias)
            #expect(speech.states(of: alias, context: context(F.enUS, cut: false)) == [.alias])
            let package = F.file("Photos.app", kind: .package)
            #expect(speech.label(for: package, parts: [.name, .states], context: context(F.enUS, cut: false)) == "Photos.app, package")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(ItemSpeechFormatter.State.allCases.map(\.word) == ["ausgeschnitten", "ausgeblendet", "geschützt", "Alias", "symbolischer Link", "Original fehlt", "Paket"])
        }
    }

    @Test func extensionsAreSpokenWhenHiddenOnlyIfEnabled() {
        LocalizationOverride.withLanguage("en") {
            let item = report(type: "PDF document", tag: "Red")
            var ctx = context(F.enUS, cut: false)
            ctx.nameFormatter = DisplayNameFormatter(showsExtensions: false)
            #expect(speech.label(for: item, parts: [.name], context: ctx) == "Quarterly Report.pdf")
            ctx.speaksExtensions = false
            #expect(speech.label(for: item, parts: [.name], context: ctx) == "Quarterly Report")
        }
    }

    @Test func foldersSpeakTheirItemCount() {
        LocalizationOverride.withLanguage("en") {
            var ctx = context(F.enUS, cut: false)
            ctx.folderItemCount = 12
            #expect(speech.label(for: F.folder("Docs"), parts: [.size], context: ctx) == "12 items")
            ctx.folderItemCount = 1
            #expect(speech.label(for: F.folder("Docs"), parts: [.size], context: ctx) == "1 item")
            ctx.folderItemCount = nil
            #expect(speech.label(for: F.folder("Docs"), parts: [.size], context: ctx).isEmpty)
        }
        LocalizationOverride.withLanguage("de") {
            var ctx = context(F.deDE, cut: false)
            ctx.folderItemCount = 12
            #expect(speech.label(for: F.folder("Docs"), parts: [.size], context: ctx) == "12 Objekte")
        }
    }

    @Test func cloudStatusWording() {
        LocalizationOverride.withLanguage("en") {
            #expect(speech.spokenCloudStatus(.cloudOnly, locale: F.enUS) == "online only")
            #expect(speech.spokenCloudStatus(.downloaded, locale: F.enUS) == "available on this Mac")
            #expect(speech.spokenCloudStatus(.pinned, locale: F.enUS) == "always keep on this device")
            #expect(speech.spokenCloudStatus(.downloading(progress: 0.45), locale: F.enUS) == "syncing, 45 percent")
            #expect(speech.spokenCloudStatus(.error(message: "x"), locale: F.enUS) == "sync error")
            #expect(speech.spokenCloudStatus(.waitingToUpload, locale: F.enUS) == "syncing", "the Availability wording, like the badge")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(speech.spokenCloudStatus(.downloading(progress: 0.45), locale: F.deDE) == "wird synchronisiert, 45 Prozent")
            #expect(speech.spokenCloudStatus(.waitingToUpload, locale: F.deDE) == "wird synchronisiert")
        }
    }

    @Test func positionAndHelp() {
        LocalizationOverride.withLanguage("en") {
            var ctx = context(F.enUS, cut: false)
            ctx.position = (12, 1_340)
            #expect(speech.label(for: F.file("a.txt"), parts: [.position], context: ctx) == "12 of 1,340")
            #expect(speech.help(returnKeyRenames: false) == "Press Return to open. Press Space for Quick Look.")
            #expect(speech.help(returnKeyRenames: true) == "Press Return to rename.")
        }
        LocalizationOverride.withLanguage("de") {
            #expect(speech.help(returnKeyRenames: false) == "Drücke den Zeilenschalter zum Öffnen. Drücke die Leertaste für die Übersicht.")
            #expect(speech.help(returnKeyRenames: true) == "Drücke den Zeilenschalter zum Umbenennen.")
        }
    }

    @Test func selectedIsNeverPartOfTheLabel() {
        for language in ["en", "de"] {
            LocalizationOverride.withLanguage(language) {
                let label = speech.label(for: report(type: "PDF", tag: "Red"), verbosity: .full, context: context(F.enUS))
                #expect(!label.lowercased().contains("selected"))
                #expect(!label.lowercased().contains("ausgewählt"))
                #expect(LocalizationAudit.isSpeakable(label))
            }
        }
    }
}

/// A11Y-G019: localized system folder names carry the language attribute, file names do not.
struct SpokenNameLanguageTests {
    @Test func localizedSystemNamesAreSpokenInTheUILanguage() {
        let desktop = FileItem(url: URL(filePath: "/Users/alex/Desktop", directoryHint: .isDirectory), displayName: "Schreibtisch", kind: .folder)
        #expect(desktop.hasLocalizedSystemName)
        #expect(ItemSpeechFormatter.nameLanguage(of: desktop, uiLanguage: "de") == "de")
        #expect(LocalizationOverride.withLanguage("de") { ItemSpeechFormatter.nameLanguage(of: desktop) } == "de")
        #expect(ItemSpeechFormatter.nameLanguage(of: desktop) != nil)
    }

    @Test func fileNamesKeepTheVoiceLanguage() {
        let report = FileItem(url: URL(filePath: "/Users/alex/Documents/Bericht.txt"), kind: .file)
        #expect(!report.hasLocalizedSystemName)
        #expect(ItemSpeechFormatter.nameLanguage(of: report, uiLanguage: "de") == nil)
        // The display codec shows ":" as "/"; that is not a localized name.
        let colon = FileItem(url: URL(filePath: "/Users/alex/a:b.txt"), displayName: FileNameCodec.display("a:b.txt"), kind: .file)
        #expect(colon.displayName == "a/b.txt")
        #expect(!colon.hasLocalizedSystemName)
        #expect(ItemSpeechFormatter.nameLanguage(of: colon, uiLanguage: "de") == nil)
    }
}
