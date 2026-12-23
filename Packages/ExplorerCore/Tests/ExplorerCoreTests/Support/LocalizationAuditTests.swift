import Foundation
import Testing
@testable import ExplorerCore

struct LocalizationAuditTests {
    private typealias Audit = LocalizationAudit

    /// A catalog JSON with the given entries (`key: (en, de)`), all translated.
    private func catalog(_ entries: [String: Any]) throws -> Audit.Catalog {
        let json: [String: Any] = ["sourceLanguage": "en", "version": "1.0", "strings": entries]
        return try Audit.Catalog(data: JSONSerialization.data(withJSONObject: json), name: "Test")
    }

    private func unit(_ value: String, state: String = "translated") -> [String: Any] {
        ["stringUnit": ["state": state, "value": value]]
    }

    private func simple(_ en: String, _ de: String) -> [String: Any] {
        ["localizations": ["en": unit(en), "de": unit(de)]]
    }

    private func plural(_ en: (String, String), _ de: (String, String)?) -> [String: Any] {
        var localizations: [String: Any] = ["en": ["variations": ["plural": ["one": unit(en.0), "other": unit(en.1)]]]]
        if let de { localizations["de"] = ["variations": ["plural": ["one": unit(de.0), "other": unit(de.1)]]] }
        else { localizations["de"] = ["variations": ["plural": ["other": unit(en.1)]]] }
        return ["localizations": localizations]
    }

    private func rules(_ findings: [Audit.Finding]) -> Set<Audit.Rule> { Set(findings.map(\.rule)) }

    private func audit(_ entries: [String: Any], options: Audit.Options = Audit.Options()) throws -> [Audit.Finding] {
        Audit.audit(try catalog(entries), options: options)
    }

    // MARK: Completeness and placeholders (OPS-G040 rules 1 and 2)

    @Test func cleanCatalogsPass() throws {
        let findings = try audit([
            "ok.plain": simple("Open", "Öffnen"),
            "ok.menu": simple("Properties…", "Eigenschaften\u{00A0}…"),
            "ok.count %lld": plural(("%lld item", "%lld items"), ("%lld Objekt", "%lld Objekte")),
            "ok.two %@ %@": simple("%1$@ of %2$@", "%1$@ von %2$@"),
        ])
        #expect(findings.isEmpty, "\(findings)")
    }

    @Test func missingGermanValue() throws {
        let findings = try audit(["a.key": ["localizations": ["en": unit("Open")]]])
        #expect(rules(findings) == [.missingLanguage])
        #expect(findings.first?.language == "de")
    }

    @Test func untranslatedAndEmptyValues() throws {
        let findings = try audit([
            "a.new": ["localizations": ["en": unit("Open"), "de": unit("Öffnen", state: "needs_review")]],
            "a.empty": ["localizations": ["en": unit("Open"), "de": unit(" ")]],
        ])
        #expect(rules(findings) == [.notTranslated, .emptyValue])
    }

    @Test func missingPluralForm() throws {
        let findings = try audit(["a.count %lld": plural(("%lld item", "%lld items"), nil)])
        #expect(rules(findings).contains(.missingPluralForm))
    }

    @Test func placeholderMismatch() throws {
        let findings = try audit(["a.name %@": simple("Open “%@”", "Öffnen")])
        #expect(rules(findings) == [.placeholderMismatch])
    }

    @Test func keyPrefixes() throws {
        let findings = try audit(["foreign.key": simple("A", "A")], options: Audit.Options(allowedKeyPrefixes: ["format."]))
        #expect(rules(findings) == [.keyPrefix])
    }

    // MARK: Style (OPS-G037)

    @Test func formalAddressIsRejected() throws {
        for text in ["Möchten Sie fortfahren?", "Sie können das später ändern.", "Ihre Dateien", "Wir helfen Ihnen."] {
            #expect(rules(try audit(["a": simple("Continue?", text)])).contains(.informalAddress), "\(text)")
        }
        #expect(!Audit.usesFormalAddress("Möchtest du fortfahren?"))
        let allowed = try audit(["quote": simple("Quote", "Sie können")], options: Audit.Options(informalAddressAllowlist: ["quote"]))
        #expect(!rules(allowed).contains(.informalAddress))
    }

    @Test func ellipsesQuotesAndApostrophes() throws {
        #expect(rules(try audit(["a": simple("Open...", "Öffnen …")])).contains(.asciiEllipsis))
        #expect(rules(try audit(["a": simple("Open…", "Öffnen…")])) == [.germanEllipsisSpacing])
        #expect(rules(try audit(["a": simple("Open…", "Öffnen …")])) == [.germanEllipsisSpacing])
        #expect(rules(try audit(["a": simple("Open …", "Öffnen\u{00A0}…")])) == [.englishEllipsisSpacing])
        #expect(rules(try audit(["a %@": simple("Open \"%@\"", "Öffnen „%@“")])) == [.asciiQuotesAroundPlaceholder])
        #expect(rules(try audit(["a": simple("Can't open", "Nicht möglich")])) == [.asciiApostrophe])
        #expect(Audit.germanEllipsisIsSpaced("Warten auf „IMG“\u{00A0}…"))
        #expect(Audit.germanEllipsisIsSpaced("(…)"))
    }

    @Test func positionalPlaceholdersAndCounts() throws {
        #expect(rules(try audit(["a %@ %@": simple("%@ of %@", "%1$@ von %2$@")])) == [.positionalPlaceholders])
        #expect(rules(try audit(["a.count %lld": simple("%lld items", "%lld Objekte")])) == [.countWithoutPlural])
        let exempt = try audit(["a.code %lld": simple("Error %lld", "Fehler %lld")], options: Audit.Options(nonCountKeys: ["a.code %lld"]))
        #expect(exempt.isEmpty)
    }

    @Test func titleCaseHeuristic() throws {
        let options = Audit.Options(titleCaseKeyPatterns: [#"^menu\."#])
        #expect(rules(try audit(["menu.item": simple("Move to trash", "In den Papierkorb legen")], options: options)) == [.titleCase])
        #expect(try audit(["menu.item": simple("Move to Trash", "In den Papierkorb legen")], options: options).isEmpty)
        #expect(Audit.isTitleCase("Show Package Contents"))
        #expect(!Audit.isTitleCase("Show package contents"))
    }

    // MARK: Glossary (OPS-G036, OPS-G039, PANE-168)

    @Test func forbiddenVariantsNameTheConcept() throws {
        let findings = try audit(["dialog.retry.button": simple("Try Again", "Wiederholen")])
        #expect(rules(findings) == [.forbiddenTerm])
        #expect(findings.first?.message.contains("tryAgain") == true)
        #expect(try audit(["edit.redo.title": simple("Redo", "Wiederholen")]).isEmpty)
        for (en, de) in [("Item", "Element"), ("Alias", "Verknüpfung"), ("Gallery", "Galerie"), ("Paste", "Einfügen"),
                         ("Preview", "Vorschaufenster"), ("Undo", "Rückgängig"), ("Tab", "Registerkarte")] {
            #expect(rules(try audit(["x": simple(en, de)])) == [.forbiddenTerm], "\(de)")
        }
        #expect(rules(try audit(["x": simple("Recycle Bin", "Papierkorb")])) == [.forbiddenTerm])
        #expect(rules(try audit(["file.properties": simple("Get Info", "Informationen")])) == [.forbiddenTerm])
        #expect(try audit(["help.more": simple("More", "Weitere Informationen")]).isEmpty)
    }

    @Test func glossaryRoundTripsThroughJSON() throws {
        let glossary = Audit.Glossary.builtIn
        let decoded = try Audit.Glossary(jsonData: glossary.jsonData())
        #expect(decoded == glossary)
        #expect(glossary.concept("previewPane")?.german == "Vorschaubereich")
        #expect(glossary.concept("gallery")?.german == "Katalog")
    }

    /// OPS-G036: `Localization/Glossary.json` is the bundled glossary and holds every concept of
    /// the §6.4 table with English, German, forbidden variants and a status.
    @Test func glossaryJSONHoldsEveryConceptOfTheTable() throws {
        let bundled = try Audit.Glossary.bundled()
        #expect(bundled == Audit.Glossary.builtIn, "builtIn is the bundled Glossary.json")
        let repository = try Audit.Glossary(jsonData: Data(contentsOf: RepositoryCatalogs.glossaryURL))
        #expect(repository == bundled, "the bundle carries the repository file")
        let table = [
            "app", "computer", "home", "quickAccess", "recent", "gallery", "trash", "moveToTrash", "deletePermanently", "emptyTrash",
            "restore", "properties", "navigationPane", "detailsPane", "previewPane", "addressBar", "commandBar", "tab", "folder", "item",
            "alias", "createAlias", "fileNameExtension", "copyAsPath", "paste", "moveTo", "moveItemHere", "undo", "redo", "tryAgain",
            "skip", "cancel", "stop", "continue", "replace", "keepBoth", "applyToAll", "moreDetails", "fewerDetails", "fileOperations",
            "newFolder", "hiddenItems", "share", "eject", "mount", "drive", "quickLook", "standardFolders",
        ]
        for id in table { #expect(bundled.concept(id) != nil, "\(id) is missing") }
        let ids = bundled.concepts.map(\.id)
        #expect(Set(ids).count == ids.count, "concept identifiers are unique")
        for concept in bundled.concepts {
            #expect(!concept.english.isEmpty && !concept.german.isEmpty, "\(concept.id)")
            for variant in concept.forbidden {
                #expect(["en", "de"].contains(variant.language), "\(concept.id)")
                #expect((try? NSRegularExpression(pattern: variant.pattern)) != nil, "\(concept.id): /\(variant.pattern)/")
            }
        }
        let expected: [(String, String, String)] = [
            ("fileNameExtension", "file name extension", "Dateinamenerweiterung"), ("copyAsPath", "Copy as Path", "Als Pfad kopieren"),
            ("moveTo", "Move To…", "Verschieben nach …"), ("moveItemHere", "Move Item Here", "Objekt hierher bewegen"),
            ("redo", "Redo", "Wiederholen"), ("skip", "Skip", "Überspringen"), ("cancel", "Cancel", "Abbrechen"), ("stop", "Stop", "Stoppen"),
            ("continue", "Continue", "Fortfahren"), ("replace", "Replace", "Ersetzen"), ("keepBoth", "Keep Both", "Beide behalten"),
            ("moreDetails", "More details", "Mehr Details"), ("fewerDetails", "Fewer details", "Weniger Details"),
            ("deletePermanently", "Delete Permanently…", "Endgültig löschen …"), ("emptyTrash", "Empty Trash…", "Papierkorb entleeren …"),
            ("drive", "drive (Windows concept) / volume", "Laufwerk / Volume"), ("itemCheckBoxes", "Item check boxes", "Kontrollkästchen für Objekte"),
            ("homeFolder", "Home Folder", "Benutzerordner"),
        ]
        for (id, english, german) in expected {
            #expect(bundled.concept(id)?.english == english, "\(id)")
            #expect(bundled.concept(id)?.german == german, "\(id)")
        }
    }

    /// OPS-G036, OPS-G039: no value of any String Catalog of the repository uses a forbidden variant.
    @Test(.enabled(if: RepositoryCatalogs.isAvailable, "the repository checkout is available"))
    func everyCatalogOfTheRepositoryFollowsTheGlossary() throws {
        let glossary = Audit.Glossary.builtIn
        #expect(glossary.concepts.count >= 50)
        let catalogs = try RepositoryCatalogs.all()
        #expect(catalogs.count >= 15)
        var findings: [Audit.Finding] = []
        for catalog in catalogs {
            for entry in catalog.entries where entry.shouldTranslate {
                for (language, values) in entry.values {
                    for value in values {
                        findings += glossary.check(value.text, language: language, key: entry.key).map {
                            Audit.Finding(rule: $0.rule, key: "\(catalog.name): \($0.key)", language: $0.language, message: $0.message)
                        }
                    }
                }
            }
        }
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    /// OPS-G039: each resolution is a forbidden-variant rule; seeding a variant fails with the
    /// concept name, and the exempt keys (the Tools-menu title, typed Windows names) pass.
    @Test(arguments: [
        ("view.itemCheckBoxes.title", "Item Check Boxes", "Kontrollkästchen für Elemente", "itemCheckBoxes"),
        ("view.itemCheckBoxes.title", "Item checkboxes", "Kontrollkästchen für Objekte", "itemCheckBoxes"),
        ("go.homeFolder.title", "Home Folder", "Home-Ordner", "homeFolder"),
        ("go.homeFolder.title", "Home Folder", "Basisordner", "homeFolder"),
        ("app.settings.title", "Folder Options…", "Einstellungen\u{00A0}…", "settings"),
        ("app.settings.title", "Settings…", "Ordneroptionen\u{00A0}…", "settings"),
        ("app.settings.title", "Preferences…", "Einstellungen\u{00A0}…", "settings"),
        ("dialog.retry.button", "Try Again", "Wiederholen", "tryAgain"),
        ("edit.redo.title", "Redo", "Wiederherstellen", "redo"),
        ("x.preview", "Preview pane", "Vorschaufenster", "previewPane"),
        ("x.computer", "This PC", "Dieser Mac", "computer"),
        ("x.trash", "Empty Trash", "Papierkorb leeren", "emptyTrash"),
        ("dialog.moreDetails", "More details", "Weitere Details", "moreDetails"),
        ("dialog.fewerDetails", "Fewer Details", "Weniger Details", "fewerDetails"),
        ("x.keepBoth", "Keep Both", "Beides behalten", "keepBoth"),
        ("x.skip", "Skip", "Auslassen", "skip"),
        ("x.paste", "Paste", "Einfügen", "paste"),
        ("x.extension", "File name extension", "Dateiendung", "fileNameExtension"),
        // The Home page is „Start“; „Benutzerordner“ is the user's folder (OPS-G039).
        ("location.home.title", "Home", "Startseite", "home"),
        ("command.go.home.title", "Home", "Benutzerordner", "home"),
        ("address.name.home", "Home", "Home", "home"),
        ("command.nav.showHome.title", "Show Home", "Benutzerordner anzeigen", "home"),
        // Recent → „Zuletzt verwendet“; the Recents location of Appendix A keeps „Zuletzt benutzt“.
        ("home.section.recent", "Recent", "Zuletzt benutzt", "recent"),
        ("setting.privacy.showRecentFiles.label", "Show recently used files", "Zuletzt benutzte Dateien anzeigen", "recent"),
        ("command.go.recents.title", "Recents", "Zuletzt verwendet", "recent"),
    ])
    func seededForbiddenVariantsNameTheirConcept(key: String, english: String, german: String, concept: String) throws {
        let findings = try audit([key: simple(english, german)]).filter { $0.rule == .forbiddenTerm }
        #expect(!findings.isEmpty, "\(key): \(english) / \(german)")
        #expect(findings.contains { $0.message.contains("“\(concept)”") }, "\(findings)")
    }

    @Test func exemptKeysKeepTheirTerms() throws {
        // The Tools-menu title of Settings (Appendix A app.settings), the Windows names the address
        // bar accepts (NAV-045) and the Windows key names of "Coming from Windows".
        #expect(try audit(["command.app.settings.title.toolsMenu": simple("Folder Options…", "Ordneroptionen\u{00A0}…")]).isEmpty)
        #expect(try audit(["address.name.thisPC": simple("This PC", "Dieser PC")]).isEmpty)
        #expect(try audit(["address.name.recycleBin": simple("Recycle Bin", "Papierkorb")]).isEmpty)
        #expect(try audit(["commandFinder.keywords.trash": simple("Recycle Bin", "Papierkorb leeren")]).isEmpty)
        #expect(try audit(["shortcut.windows.modifier.ctrl": simple("Ctrl", "Strg")]).isEmpty)
        #expect(try audit(["dialog.moreDetails": simple("More details", "Mehr Details")]).isEmpty)
        #expect(try audit(["edit.redo.title": simple("Redo", "Wiederholen")]).isEmpty)
        #expect(try audit(["view.itemCheckBoxes.title": simple("Item Check Boxes", "Kontrollkästchen für Objekte")]).isEmpty)
        // OPS-G039: the Recents location (go.recents, typed "Recents") is „Zuletzt benutzt“ per
        // Appendix A; the user's folder is „Benutzerordner“; the Home key is „Pos1“.
        #expect(try audit(["command.go.recents.title": simple("Recents", "Zuletzt benutzt")]).isEmpty)
        #expect(try audit(["address.name.recents": simple("Recents", "Zuletzt benutzt")]).isEmpty)
        #expect(try audit(["home.section.recent": simple("Recent", "Zuletzt verwendet")]).isEmpty)
        #expect(try audit(["command.go.homeFolder.title": simple("Home Folder", "Benutzerordner")]).isEmpty)
        #expect(try audit(["setting.general.startLocation.value.homeFolder": simple("Home folder", "Benutzerordner")]).isEmpty)
        #expect(try audit(["location.home.title": simple("Home", "Start")]).isEmpty)
        #expect(try audit(["shortcut.windows.key.home": simple("Home", "Home")]).isEmpty)
    }

    // MARK: Verification status of the OPS messages (OPS-G038)

    /// OPS-G038: every `ops.` message of every catalog of the repository has a verification
    /// status (windows-verified, finder-verified or proposal) in Glossary.json.
    @Test(.enabled(if: RepositoryCatalogs.isAvailable, "the repository checkout is available"))
    func everyOpsMessageOfTheRepositoryHasAVerificationStatus() throws {
        let glossary = Audit.Glossary.builtIn
        var findings: [Audit.Finding] = []
        var messages = 0
        for catalog in try RepositoryCatalogs.all() {
            messages += catalog.keys.filter(Audit.Glossary.needsMessageStatus).count
            findings += glossary.missingMessageStatusFindings(in: catalog)
        }
        #expect(messages >= 360, "the ops messages of DialogsUI and Operations and the template names of Operations")
        #expect(findings.isEmpty, "\(findings.prefix(20))")
        #expect((glossary.messages["ExplorerDialogsUI"]?.count ?? 0) >= 117)
        #expect((glossary.messages["ExplorerOperations"]?.count ?? 0) >= 250)
        let templates = glossary.messages["ExplorerOperations"]?.keys.filter { $0.hasPrefix("template.") } ?? []
        #expect(templates.count >= 23, "the New ▸ template titles and default names (OPS-097)")
        #expect(glossary.messageRecord(catalog: "ExplorerOperations", key: "template.textDocument.newName")?.status == .windowsVerified)
    }

    /// OPS-G038: no record names a key that its catalog does not have (a removed or renamed key
    /// takes its record with it).
    @Test(.enabled(if: RepositoryCatalogs.isAvailable, "the repository checkout is available"))
    func noVerificationStatusIsRecordedForAKeyThatNoLongerExists() throws {
        let findings = Audit.Glossary.builtIn.staleMessageRecordFindings(in: try RepositoryCatalogs.all())
        #expect(findings.isEmpty, "\(findings.prefix(20))")
        // The rule itself.
        let glossary = Audit.Glossary(concepts: [], messages: ["Test": ["ops.kept": .init(.proposal), "ops.removed": .init(.proposal)],
                                                               "Gone": ["ops.any": .init(.proposal)]])
        let stale = glossary.staleMessageRecordFindings(in: [try catalog(["ops.kept": simple("Kept", "Behalten")])])
        #expect(stale.map(\.key) == ["ops.any", "ops.removed"])
        #expect(stale.allSatisfy { $0.rule == .staleVerificationStatus })
        #expect(Audit.Glossary.needsMessageStatus("template.textDocument.newName"))
        #expect(!Audit.Glossary.needsMessageStatus("command.file.open.title"))
    }

    /// The records are consistent: verified entries name where they were checked, proposals do
    /// not; every status is one of the three states.
    @Test func messageStatusesNameTheirSource() throws {
        let glossary = try Audit.Glossary.bundled()
        var counts: [Audit.Glossary.MessageStatus: Int] = [:]
        for (catalog, records) in glossary.messages {
            #expect(!records.isEmpty, "\(catalog)")
            for (key, record) in records {
                #expect(Audit.Glossary.needsMessageStatus(key), "\(catalog): \(key)")
                counts[record.status, default: 0] += 1
                switch record.status {
                case .windowsVerified, .finderVerified:
                    #expect(record.source?.isEmpty == false, "\(catalog): \(key) is verified without a source")
                case .proposal:
                    #expect(record.source == nil, "\(catalog): \(key)")
                }
            }
        }
        #expect((counts[.finderVerified] ?? 0) >= 40)
        #expect((counts[.proposal] ?? 0) > 0)
        // Samples: Finder's own Skip / Überspringen and Empty Trash / Papierkorb entleeren.
        #expect(glossary.messageRecord(catalog: "ExplorerOperations", key: "ops.button.skip")?.status == .finderVerified)
        #expect(glossary.messageRecord(catalog: "ExplorerOperations", key: "ops.delete.emptyTrash.button")?.source?.contains("Finder.app") == true)
        #expect(glossary.messageRecord(catalog: "ExplorerDialogsUI", key: "ops.conflict.title")?.status == .proposal)
    }

    @Test func aMessageWithoutAStatusIsReported() throws {
        let glossary = Audit.Glossary(concepts: [], messages: ["Test": ["ops.known": .init(.proposal)]])
        let catalog = try catalog([
            "ops.known": simple("Known", "Bekannt"), "ops.new": simple("New", "Neu"), "other.key": simple("Other", "Andere"),
        ])
        let findings = glossary.missingMessageStatusFindings(in: catalog)
        #expect(findings.map(\.key) == ["ops.new"])
        #expect(findings.first?.rule == .missingVerificationStatus)
        #expect(findings.first?.message.contains("Test") == true)
        // The statuses survive a JSON round trip; an older glossary without them still decodes.
        let decoded = try Audit.Glossary(jsonData: glossary.jsonData())
        #expect(decoded == glossary)
        let old = try Audit.Glossary(jsonData: Data(#"{"concepts": []}"#.utf8))
        #expect(old.messages.isEmpty)
        #expect(Audit.Glossary.MessageStatus(rawValue: "windows-verified") == .windowsVerified)
        #expect(Audit.Glossary.MessageStatus(rawValue: "finder-verified") == .finderVerified)
    }

    @Test func unverifiedWindowsVerbatimStringsBlockARelease() {
        let gate = Audit.Glossary(concepts: [
            .init(id: "verified", english: "A", german: "A", isWindowsVerbatim: true),
            .init(id: "pending", english: "New folder", german: "Neuer Ordner", status: .unverified, isWindowsVerbatim: true),
            .init(id: "plain", english: "B", german: "B", status: .unverified),
        ])
        #expect(gate.unverifiedWindowsVerbatimFindings().map(\.key) == ["pending"])
        // The Windows-verbatim names stay unverified until they are checked against a German
        // Windows 11 installation (OPS-G041, manual step); the release gate reports exactly them.
        let pending = Audit.Glossary.builtIn.unverifiedWindowsVerbatimFindings().map(\.key)
        #expect(Set(pending).isSubset(of: ["newFolder", "copyName", "applyToAll"]))
        for id in pending { #expect(Audit.Glossary.builtIn.concept(id)?.isWindowsVerbatim == true) }
    }

    // MARK: Search UI (SRCH-110)

    /// SRCH-110: the German search texts of every catalog use „Objekte“ (never „Elemente“),
    /// the informal „du“, German quotes „…“ and a no-break space before „…“.
    @Test(.enabled(if: RepositoryCatalogs.isAvailable, "the repository checkout is available"))
    func germanSearchTextsOfEveryCatalogFollowTheStyle() throws {
        var findings: [Audit.Finding] = []
        var searchKeys = 0
        for catalog in try RepositoryCatalogs.all() {
            searchKeys += catalog.keys.filter(Audit.isSearchKey).count
            findings += Audit.auditGermanSearchStyle(catalog).map {
                Audit.Finding(rule: $0.rule, key: "\(catalog.name): \($0.key)", language: $0.language, message: $0.message)
            }
        }
        #expect(searchKeys > 150)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    @Test func germanSearchStyleRules() throws {
        let catalog = try catalog([
            "search.empty": simple("No items match your search.", "Keine Elemente entsprechen deiner Suche."),
            "search.formal": simple("Refine your search", "Verfeinern Sie Ihre Suche"),
            "search.quotes %@": simple("Search for “%@”", "Nach \"%@\" suchen"),
            "search.closing %@": simple("Search for “%@”", "Nach „%@” suchen"),
            "search.ellipsis": simple("Searching…", "Wird gesucht…"),
            "search.ok %@": simple("Search for “%@”…", "Nach „%@“ suchen\u{00A0}…"),
            "location.tag.empty": simple("No items", "Keine Elemente"),
            "home.title": simple("Home", "Elemente"),
        ])
        let findings = Audit.auditGermanSearchStyle(catalog)
        let byKey = Dictionary(grouping: findings, by: \.key).mapValues { Set($0.map(\.rule)) }
        #expect(byKey["search.empty"] == [.forbiddenTerm])
        #expect(byKey["search.formal"] == [.informalAddress])
        #expect(byKey["search.quotes %@"] == [.germanQuotes])
        #expect(byKey["search.closing %@"] == [.germanQuotes])
        #expect(byKey["search.ellipsis"] == [.germanEllipsisSpacing])
        #expect(byKey["search.ok %@"] == nil)
        #expect(byKey["location.tag.empty"] == [.forbiddenTerm])
        #expect(byKey["home.title"] == nil, "only search keys")
        #expect(Audit.isSearchKey("command.search.optionsMenu.title"))
        #expect(Audit.isSearchKey("setting.search.thisMacPersonalFoldersOnly.label"))
        #expect(Audit.isSearchKey("saveSearch.title"))
        #expect(Audit.isSearchKey("state.searching.accessibilityValue"))
        #expect(!Audit.isSearchKey("command.file.open.title"))
        // The tag-view texts of the SRCH-110 table.
        for key in ["tag.placeholder %@", "tag.tab.tooltip %@", "tag.coverage.banner %@", "tag.color.6", "state.tag.empty %@",
                    "location.tag.noLongerUsed %@", "operation.action.addTag %@", "operation.action.removeTag %@", "drop.caption.addTag %@"] {
            #expect(Audit.isSearchKey(key), "\(key)")
        }
        #expect(!Audit.isSearchKey("command.tag.addToFavorites.title"))
        #expect(!Audit.isSearchKey("tagged.files"))
        let tags = try self.catalog([
            "tag.empty %@": simple("There are no items with the tag “%@”.", "Es gibt keine Elemente mit dem Tag „%@“."),
            "state.tag.gone %@": simple("The tag “%@” is no longer used.", "Das Tag \"%@\" wird nicht mehr verwendet."),
            "operation.action.removeTag %@": simple("Remove Tag “%@”", "Tag „%@“ entfernen"),
        ])
        let tagFindings = Dictionary(grouping: Audit.auditGermanSearchStyle(tags), by: \.key).mapValues { Set($0.map(\.rule)) }
        #expect(tagFindings["tag.empty %@"] == [.forbiddenTerm])
        #expect(tagFindings["state.tag.gone %@"] == [.germanQuotes])
        #expect(tagFindings["operation.action.removeTag %@"] == nil)
        #expect(Audit.usesGermanQuotes("„A“ und ‚B‘"))
        #expect(!Audit.usesGermanQuotes("\"A\""))
        #expect(!Audit.usesGermanQuotes("„A”"))
        // The general style audit applies the quote rule to every German value.
        #expect(rules(try audit(["a %@": simple("Open “%@”", "„%@” öffnen")])) == [.germanQuotes])
    }

    // MARK: Spoken strings (A11Y-G019)

    @Test func spokenStringsAvoidEllipsesChevronsAndEmoji() throws {
        #expect(rules(try audit(["a11y.item.x": simple("Loading…", "Wird geladen\u{00A0}…")])).contains(.unspeakableCharacters))
        #expect(rules(try audit(["accessibility.path": simple("Home › Docs", "Start › Dokumente")])) == [.unspeakableCharacters])
        #expect(rules(try audit(["a11y.item.y": simple("Done 🎉", "Fertig")])) == [.unspeakableCharacters])
        #expect(try audit(["menu.more": simple("More…", "Mehr\u{00A0}…")]).isEmpty)
        #expect(Audit.isSpeakable("12 of 340, © 2026"))
    }

    /// A11Y-G019: spoken keys outside the `accessibility.`/`a11y.` prefixes are linted too.
    @Test(arguments: [
        "grid.accessibility.value %@ %lld %lld", "group.accessibility.collapsed %lld", "navigationPane.accessibility.label",
        "address.accessibility.pathPart %@ %@", "header.accessibility.sortedAscending %@", "state.loading.announcement %@",
        "preview.image.accessibility.photo", "home.section.accessibility.expanded %lld", "home.section.announce.collapsed %@",
        "state.empty.accessibilityValue", "rename.field.accessibilityLabel", "navigation.rotor.cutItems", "tag.tab.axLabel %@",
        "properties.security.lockSpoken", "cloud.status.a11yShared %@ %@", "settings.restoreDefaults.announcement %@",
        "quickLook.announcement %@ %lld %lld",
    ])
    func spokenKeysAreDetectedBySegment(key: String) throws {
        #expect(Audit.isSpokenKey(key))
        let findings = try audit([key: simple("Loading…", "Wird geladen\u{00A0}…")]).filter { $0.rule == .unspeakableCharacters }
        #expect(findings.count == 2, "\(key)")
        let off = try audit([key: simple("Loading…", "Wird geladen\u{00A0}…")], options: Audit.Options(detectsSpokenKeySegments: false))
        #expect(!rules(off).contains(.unspeakableCharacters))
    }

    @Test(arguments: [
        "setting.accessibility.reduceMotion.label", "settings.accessibility.openSystemSettings", "settings.tab.accessibility.title",
        "settings.section.accessibility.voiceOver", "shortcut.reserved.accessibilityShortcuts", "command.file.open.title", "search.placeholder",
    ])
    func shownTextsAreNotSpokenKeys(key: String) {
        #expect(!Audit.isSpokenKey(key))
    }

    /// A11Y-G019: no spoken string of any catalog contains "…", "›" or an emoji.
    @Test(.enabled(if: RepositoryCatalogs.isAvailable, "the repository checkout is available"))
    func spokenStringsOfEveryCatalogAreSpeakable() throws {
        var findings: [Audit.Finding] = []
        var spoken = 0
        for catalog in try RepositoryCatalogs.all() {
            spoken += catalog.keys.filter { Audit.isSpokenKey($0) || $0.hasPrefix("accessibility.") || $0.hasPrefix("a11y.") }.count
            findings += Audit.audit(catalog, options: Audit.Options(glossary: nil, checksStyle: false))
                .filter { $0.rule == .unspeakableCharacters }
                .map { Audit.Finding(rule: $0.rule, key: "\(catalog.name): \($0.key)", language: $0.language, message: $0.message) }
        }
        #expect(spoken > 200)
        #expect(findings.isEmpty, "\(findings.prefix(20))")
    }

    // MARK: Usage (OPS-G040 rule 1)

    @Test func usageFindsMissingAndUnusedKeys() throws {
        let source = """
        let a = loc("used.key")
        let b = loc("count.items \\(count)")
        // loc("comment.key") is documentation
        let c = locKey("table.key")
        """
        let keys = Audit.sourceKeys(inSwiftSource: source)
        #expect(keys == ["used.key", "count.items %", "table.key"])
        let catalog = try catalog([
            "used.key": simple("A", "A"), "count.items %lld": simple("A", "A"), "table.key": simple("A", "A"), "stale.key": simple("A", "A"),
        ])
        let findings = Audit.auditUsage(of: catalog, sourceKeys: keys.union(["missing.key"]))
        #expect(Set(findings.map { "\($0.rule.rawValue):\($0.key)" }) == ["missingKey:missing.key", "unusedKey:stale.key"])
        #expect(Audit.normalizedCatalogKey("a %1$@ b %lld") == "a % b %")
        #expect(Audit.normalizedSourceKey("x \\(f(a, (b))) y") == "x % y")
    }

    @Test func placeholders() {
        #expect(Audit.placeholders(in: "%1$@ of %2$lld (%%)") == ["%@", "%lld"])
        #expect(Audit.placeholders(in: "50%") == [])
        #expect(Audit.placeholders(in: "%#@count@") == ["%#@"])
    }

    @Test func invalidCatalogsThrow() {
        #expect(throws: ExplorerError.self) { try Audit.Catalog(data: Data("not json".utf8)) }
        #expect(throws: ExplorerError.self) { try Audit.Catalog(data: Data("{}".utf8)) }
    }
}

/// The String Catalogs and the glossary of the repository checkout (the tests read them when
/// the sources are available, like the Appendix C catalog tests).
enum RepositoryCatalogs {
    /// The repository root: five levels above `Packages/ExplorerCore/Tests/ExplorerCoreTests/Support`.
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// `Packages/ExplorerCore/Sources/ExplorerCore/Resources/Localization/Glossary.json`.
    static let glossaryURL = root.appendingPathComponent("Packages/ExplorerCore/Sources/ExplorerCore/Resources/Localization/Glossary.json")

    static var isAvailable: Bool { FileManager.default.fileExists(atPath: root.appendingPathComponent("Packages").path) }

    /// Every `.xcstrings` file of the packages and the app (build products excluded).
    static func all() throws -> [LocalizationAudit.Catalog] {
        var urls: [URL] = []
        for folder in ["Packages", "App"] {
            let base = root.appendingPathComponent(folder)
            guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else { continue }
            for case let url as URL in enumerator {
                let path = String(url.path.dropFirst(base.path.count))
                if path.contains("/.build/") || path.contains("/build/") || path.contains("/.swiftpm/") { continue }
                if url.pathExtension == "xcstrings" { urls.append(url) }
            }
        }
        return try urls.sorted { $0.path < $1.path }.map { try LocalizationAudit.Catalog(contentsOf: $0) }
    }
}
