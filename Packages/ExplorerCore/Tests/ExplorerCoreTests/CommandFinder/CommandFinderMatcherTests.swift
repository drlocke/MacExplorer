import Foundation
import Testing
@testable import ExplorerCore

/// Matching of Find Command or Folder… (PAL-003).
struct CommandFinderMatcherTests {
    private func score(_ query: String, _ title: String, tolerant: Bool = false) -> Double? {
        CommandFinderMatcher.score(CommandFinderQuery(query), in: CommandFinderField.fields(.title, title), tolerant: tolerant)
    }

    private func highlighted(_ query: String, _ title: String) -> [String] {
        CommandFinderMatcher.highlights(CommandFinderQuery(query), in: title).map { (title as NSString).substring(with: $0) }
    }

    @Test(arguments: [
        ("umben", "Umbenennen"), ("RENAME", "Rename"), ("folder new", "New Folder"), ("nf", "New Folder"), ("nefo", "New Folder"),
        ("cp", "Copy as Path"), ("ordner", "Neuer Unterordner"), ("cafe", "Café"), ("loschen", "Löschen"), ("loeschen", "Löschen"),
        ("strasse", "Straße"), ("explorer", "MacExplorer"), ("e mail", "E-Mail"),
    ])
    func findsNames(query: String, title: String) {
        #expect(score(query, title) != nil, "\(query) → \(title)")
    }

    @Test(arguments: [("downlaods", "Downloads"), ("downlods", "Downloads"), ("dowmloads", "Downloads"), ("dowwnloads", "Downloads"), ("nof", "New Folder")])
    func forgivesOneSlipOnlyWhenAsked(query: String, title: String) {
        #expect(score(query, title) == nil, "\(query) → \(title)")
        #expect(score(query, title, tolerant: true) != nil, "\(query) → \(title)")
    }

    @Test(arguments: [("xyz", "New Folder"), ("folder trash", "New Folder"), ("", "New Folder"), ("wn", "Downloads"), ("ab", "Tab")])
    func leavesOutWhatDoesNotFit(query: String, title: String) {
        #expect(score(query, title, tolerant: true) == nil, "\(query) → \(title)")
    }

    @Test func betterMatchesScoreHigher() throws {
        let whole = try #require(score("open", "Open"))
        let start = try #require(score("open", "Open With"))
        let later = try #require(score("open", "Reopen and Open"))
        let prefix = try #require(score("ope", "Open With"))
        let inside = try #require(score("pen", "Open With"))
        let initials = try #require(score("ow", "Open With"))
        let slip = try #require(score("oepn", "Open With", tolerant: true))
        #expect(whole > start && start > prefix && prefix > initials && initials > inside && inside > slip)
        #expect(start > later)
    }

    @Test func aNameCountsMoreThanAKeywordAndTheMenuLeast() throws {
        func score(as role: CommandFinderField.Role) throws -> Double {
            try #require(CommandFinderMatcher.score(CommandFinderQuery("trash"), in: CommandFinderField.fields(role, "Trash")))
        }
        #expect(try score(as: .title) > score(as: .otherTitle))
        #expect(try score(as: .otherTitle) > score(as: .keyword))
        #expect(try score(as: .keyword) > score(as: .place))
    }

    @Test func theMatchedLettersAreHighlighted() {
        #expect(highlighted("umben", "Umbenennen") == ["Umben"])
        #expect(highlighted("nf", "New Folder") == ["N", "F"])
        #expect(highlighted("folder new", "New Folder") == ["New", "Folder"])
        #expect(highlighted("loesch", "Endgültig löschen") == ["lösch"])
        #expect(highlighted("dir", "👩‍💻 Direct") == ["Dir"], "characters outside the BMP keep the offsets right")
        #expect(highlighted("papierkorb", "Move to Trash").isEmpty, "found by another language, nothing to highlight")
    }

    @Test(arguments: [
        ("/Users", CommandFinderQuery.AddressForm.certain), ("~/Documents", .certain), ("\\\\server\\share", .certain), ("C:\\Users", .certain), ("C:", .certain),
        ("%TEMP%", .certain), ("$HOME", .certain), ("smb://server", .certain), ("shell:Downloads", .certain), ("Documents/Invoices", .possible),
        ("Rename", .none), ("Light / Dark", .none), ("", .none), ("a: b", .none), ("%", .none),
    ])
    func recognizesPathsAndAddresses(text: String, form: CommandFinderQuery.AddressForm) {
        #expect(CommandFinderQuery(text).addressForm == form, "\(text)")
    }
}

/// The order of the results of Find Command or Folder… (PAL-003, PAL-004, PAL-006).
struct CommandFinderRankingTests {
    private func entry(_ kind: CommandFinderEntry.Kind, _ title: String, detail: String = "") -> CommandFinderEntry {
        CommandFinderEntry(id: .init(kind, title), title: title, detail: detail, icon: .symbol("doc"))
    }

    private func sections(_ query: String, _ entries: [CommandFinderEntry], used: [String: Double] = [:], disabled: Set<String> = [], hidden: Set<String> = []) -> [CommandFinderSection] {
        CommandFinderRanking.sections(for: CommandFinderQuery(query), entries: entries, usage: { used[$0.key] ?? 0 }, availability: { entry in
            hidden.contains(entry.title) ? .hidden : CommandFinderAvailability(isAvailable: !disabled.contains(entry.title), reason: disabled.contains(entry.title) ? "why" : nil)
        })
    }

    @Test func theGroupWithTheBestMatchComesFirst() {
        let entries = [entry(.command, "Show Downloads in Preview"), entry(.folder, "Downloads"), entry(.command, "New Folder")]
        let found = sections("downloads", entries)
        #expect(found.map(\.content) == [.kind(.folder), .kind(.command)])
        #expect(found[1].results.map(\.title) == ["Show Downloads in Preview"])
    }

    @Test func whatCannotBeChosenComesLastWithItsReason() {
        let entries = [entry(.command, "Rename"), entry(.command, "Rename Workspace"), entry(.command, "Batch Rename")]
        let found = sections("rename", entries, disabled: ["Rename"], hidden: ["Batch Rename"])
        #expect(found.flatMap(\.results).map(\.title) == ["Rename Workspace", "Rename"])
        #expect(found.flatMap(\.results).last?.availability.reason == "why")
    }

    @Test func usedEntriesWinAgainstEquallyGoodOnesButNotAgainstBetterOnes() {
        let entries = [entry(.command, "Copy Path"), entry(.command, "Copy Name"), entry(.command, "Scopy")]
        #expect(sections("copy", entries).first?.results.first?.title == "Copy Path", "equal matches keep the menu order")
        #expect(sections("copy", entries, used: ["Copy Name": 1]).first?.results.first?.title == "Copy Name")
        #expect(sections("copy", entries, used: ["Scopy": 50]).first?.results.first?.title != "Scopy")
    }

    @Test func slipsAreForgivenOnlyWhileLittleIsFound() {
        let entries = [entry(.folder, "Downloads"), entry(.folder, "Documents")]
        #expect(sections("downlaods", entries).flatMap(\.results).map(\.title) == ["Downloads"])
        let many = (1...CommandFinderRanking.tolerantThreshold).map { entry(.command, "Tset \($0)") } + [entry(.folder, "Test")]
        #expect(!sections("tset", many).flatMap(\.results).contains { $0.title == "Test" })
    }

    /// Three letters fit many long names as initials with a gap; they must not hide the name that
    /// was meant.
    @Test func swappedInitialsOfAWholeNameWinAgainstInitialsWithAGap() {
        let entries = [entry(.command, "New: Open Templates Folder"), entry(.command, "New Folder")]
            + (1...8).map { entry(.command, "New \($0) or Folder") }
        #expect(sections("nof", entries).first?.results.first?.title == "New Folder")
        #expect(sections("nof", entries + [entry(.command, "New Office File")]).first?.results.first?.title == "New Office File")
    }

    @Test func aGroupHasALimitedNumberOfResults() {
        let entries = (1...40).map { entry(.command, "Command \($0)") }
        #expect(sections("command", entries).first?.results.count == CommandFinderEntry.Kind.command.limit)
    }

    @Test func identitiesSurviveTheirText() {
        for id in [CommandFinderEntry.ID(.command, "file.rename"), .init(.folder, "/Users/alex/a:b"), .init(.setting, "general.tabs")] {
            #expect(CommandFinderEntry.ID(id.description) == id)
        }
        #expect(CommandFinderEntry.ID("nothing:x") == nil)
        #expect(CommandFinderEntry.ID("command") == nil)
    }

    /// A frame is 16 ms, a run takes 1–3 ms in Release. The tests run the Debug code, which is about
    /// a hundred times slower, on a machine that may be busy: the bound only catches a wrong order
    /// of growth.
    @Test func everyKeyPressIsFast() {
        let commands = CommandFinderCatalog.menuBar(preset: .windows).commands.map(\.entry)
        let folders = (1...400).map { entry(.folder, "Folder \($0)", detail: "/Users/alex/Projects/Client \($0)/Files") }
        let entries = commands + folders
        let clock = ContinuousClock()
        let best = ["r", "ren", "umben", "downlaods", "zzzz", "sort by size"].map { query in
            (0..<5).map { _ in clock.measure { _ = sections(query, entries) } }.min() ?? .zero
        }
        for time in best { #expect(time < .seconds(1), "\(time)") }
    }
}

/// The commands Find Command or Folder… offers (PAL-002, PAL-004).
struct CommandFinderCatalogTests {
    private func entries(_ language: String, preset: KeyBindingPreset = .windows) -> [CommandFinderEntry] {
        LocalizationOverride.withLanguage(language) { CommandFinderCatalog.menuBar(preset: preset).commands.map(\.entry) }
    }

    private func best(_ query: String, in entries: [CommandFinderEntry]) -> CommandID? {
        CommandFinderRanking.sections(for: CommandFinderQuery(query), entries: entries, usage: { _ in 0 }, availability: { _ in .available })
            .first?.results.first?.entry.command
    }

    @Test(arguments: ["en", "de"])
    func everyCommandIsListedOnceWithItsMenu(language: String) {
        for preset in [KeyBindingPreset.windows, .finder] {
            let entries = entries(language, preset: preset)
            #expect(entries.count > 200)
            #expect(Set(entries.map(\.id)).count == entries.count)
            for entry in entries {
                #expect(!entry.title.isEmpty && !entry.detail.isEmpty, "\(entry.id)")
                #expect(!entry.title.contains("commandFinder."), "\(entry.title)")
            }
        }
    }

    @Test func theFinderItselfAndMenusAreNotListed() {
        let commands = entries("en").compactMap(\.command)
        #expect(!commands.contains(.goFindCommandOrFolder))
        #expect(!commands.contains(.tabSelect1))
        #expect(!commands.contains(.goDownloads), "a folder of its own")
        for command in commands {
            let kind = CommandCatalog.descriptor(for: command)?.kind
            #expect(kind == .action || kind == .toggle, "\(command)")
        }
    }

    /// Both languages and the words of Windows find a command, whatever language the app shows.
    @Test(arguments: ["en", "de"])
    func commandsAreFoundInBothLanguagesAndByWindowsTerms(language: String) {
        let entries = entries(language)
        for (query, command) in [("umben", CommandID.fileRename), ("rename", .fileRename), ("eigenschaften", .fileProperties), ("properties", .fileProperties),
                                 ("neuer ordner", .fileNewFolder), ("new folder", .fileNewFolder), ("papierkorb leeren", .trashEmpty), ("empty recycle bin", .trashEmpty)] {
            #expect(best(query, in: entries) == command, "\(query) in \(language)")
        }
    }

    @Test func shortTitlesNameTheirMenu() throws {
        let size = try #require(entries("en").first { $0.command == .sortBySize })
        #expect(size.title == "Sort By: Size")
        #expect(size.detail == "View ▸ Sort By")
        LocalizationOverride.withLanguage("en") {
            #expect(CommandFinderCatalog.title("Sort By Name", prefix: .sortMenu) == "Sort By Name", "the menu is not named twice")
        }
    }

    @Test func theFilledMenusAreNamedWithTheirPath() {
        let lists = LocalizationOverride.withLanguage("en") { CommandFinderCatalog.menuBar(preset: .windows).lists }
        #expect(lists.contains { $0.source == .templates && $0.path == "File ▸ New" })
        #expect(lists.contains { $0.source == .openWithApps })
        #expect(lists.allSatisfy { CommandFinderCatalog.dynamicSources.contains($0.source) })
    }

    @Test func theTablesNameCommandsAndKeysThatExist() {
        for command in CommandFinderCatalog.selectionSuggestions + CommandFinderCatalog.folderSuggestions + CommandFinderCatalog.folderCommands {
            #expect(CommandCatalog.contains(command), "\(command)")
        }
        for command in CommandFinderCatalog.keywordKeys.keys {
            #expect(CommandCatalog.contains(command), "\(command)")
            let words = CommandFinderCatalog.keywords(for: command)
            #expect(words.count >= 2 && !words.contains { $0.contains("commandFinder.") }, "\(command): \(words)")
        }
        #expect(CommandFinderCatalog.driveKeywords.count >= 2)
    }
}
