import Foundation
import Testing
@testable import ExplorerCore

struct TagMatcherTests {
    private func tags(_ names: String...) -> [FinderTag] { names.map { FinderTag(name: $0, color: .red) } }

    @Test func namesMatchCaseAndNormalizationInsensitively() {
        let view = TagRef(name: "Rot", color: .red)
        for spelling in ["Rot", "rot", "ROT"] { #expect(TagMatcher.matches(tags: tags(spelling), tag: view)) }
        let nfc = "Gr\u{00FC}n", nfd = "Gru\u{0308}n"
        #expect(TagMatcher.matches(tags: tags(nfd), tag: TagRef(name: nfc)))
        #expect(TagMatcher.matches(tags: tags(nfc), tag: TagRef(name: nfd)))
        #expect(!TagMatcher.matches(tags: tags("Grun"), tag: TagRef(name: "Grün")))
        #expect(TagMatcher.namesMatch("Work", "work"))
    }

    @Test func legacyLabelsBelongToColorNamedTagsOnly() {
        for language in ["en", "de"] {
            LocalizationOverride.withLanguage(language) {
                #expect(TagMatcher.matches(tags: [], legacyLabel: .red, tag: TagRef(name: "Rot", color: .red)) == (language == "de"))
                #expect(TagMatcher.matches(tags: [], legacyLabel: .red, tag: TagRef(name: "Red", color: .red)))
                #expect(!TagMatcher.matches(tags: [], legacyLabel: .red, tag: TagRef(name: "Urgent", color: .red)))
                #expect(!TagMatcher.matches(tags: [], legacyLabel: .blue, tag: TagRef(name: "Red", color: .red)))
            }
        }
    }

    @Test func tagsInOtherLanguagesStaySeparate() {
        LocalizationOverride.withLanguage("de") {
            let file = [FinderTag(name: "Red", color: .red)]
            #expect(TagMatcher.matches(tags: file, tag: TagRef(name: "Red", color: .red)))
            #expect(!TagMatcher.matches(tags: file, tag: TagRef(name: "Rot", color: .red)))
        }
    }

    @Test func specialCharactersMatchLiterally() {
        #expect(!TagMatcher.matches(tags: tags("AxB"), tag: TagRef(name: "A*B")))
        #expect(TagMatcher.matches(tags: tags("A*B"), tag: TagRef(name: "A*B")))
        #expect(TagMatcher.matches(tags: tags("Say \"hi\""), tag: TagRef(name: "Say \"hi\"")))
        #expect(!TagMatcher.matches(tags: tags("Say hi"), tag: TagRef(name: "Say \"hi\"")))
        #expect(!TagMatcher.matches(tags: tags("A.B"), tag: TagRef(name: "A?B")))
    }

    @Test func savedSearchQueriesEscapeQuotesAndBackslashes() {
        #expect(TagMatcher.savedSearchQuery(for: TagRef(name: "Rot")) == #"kMDItemUserTags == "Rot"c"#)
        #expect(TagMatcher.savedSearchQuery(for: TagRef(name: #"Say "hi""#)) == #"kMDItemUserTags == "Say \"hi\""c"#)
        #expect(TagMatcher.savedSearchQuery(for: TagRef(name: #"back\slash"#)) == #"kMDItemUserTags == "back\\slash"c"#)
        #expect(TagMatcher.savedSearchQuery(for: TagRef(name: "A*B")) == nil)
        #expect(TagMatcher.escapedForQueryString("Why?") == nil)
    }

    @Test func canonicalSpellingPrefersTheRegistry() {
        let registry = [TagRef(name: "Rot", color: .red), TagRef(name: "Work", color: .blue)]
        #expect(TagMatcher.canonicalTag(for: "rot", registry: registry).name == "Rot")
        #expect(TagMatcher.canonicalTag(for: "WORK", registry: registry).color == .blue)
        #expect(TagMatcher.canonicalTag(for: "urgent", registry: registry, occurrences: ["Urgent", "urgent"]).name == "Urgent")
        #expect(TagMatcher.canonicalTag(for: "new", registry: []).name == "new")
    }

    @Test func colorNamesInBothLanguages() {
        #expect(TagColor.allCases.dropFirst().compactMap { TagMatcher.colorName(for: $0, language: "en") } ==
                ["Gray", "Green", "Purple", "Blue", "Yellow", "Red", "Orange"])
        #expect(TagColor.allCases.dropFirst().compactMap { TagMatcher.colorName(for: $0, language: "de") } ==
                ["Grau", "Grün", "Lila", "Blau", "Gelb", "Rot", "Orange"])
        #expect(TagMatcher.colorName(for: .none) == nil)
    }
}
