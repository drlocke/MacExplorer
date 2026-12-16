import AppKit
import ExplorerCore
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// PANE-083: the own highlighter for the common languages.
struct SyntaxHighlighterTests {
    static func tokens(_ text: String, _ id: String) -> [(String, SyntaxTokenKind)] {
        let language = SyntaxLanguage.language(withID: id)!
        let units = Array(text.utf16)
        return SyntaxHighlighter.tokens(in: text, language: language).map { token in
            (String(decoding: units[token.location..<(token.location + token.length)], as: UTF16.self), token.kind)
        }
    }

    static func kind(of word: String, in tokens: [(String, SyntaxTokenKind)]) -> SyntaxTokenKind? {
        tokens.first { $0.0 == word }?.1
    }

    @Test func atLeastFortyLanguages() {
        #expect(SyntaxLanguage.all.count >= 40)
        #expect(Set(SyntaxLanguage.all.map(\.id)).count == SyntaxLanguage.all.count)
    }

    @Test func swiftTokens() {
        let tokens = Self.tokens("import Foundation\n/* block /* nested */ still */ let x: Int = 0x1F // note\n@MainActor func f() { print(\"a\\\"b\") }", "swift")
        #expect(Self.kind(of: "import", in: tokens) == .keyword)
        #expect(Self.kind(of: "Foundation", in: tokens) == .type)
        #expect(Self.kind(of: "/* block /* nested */ still */", in: tokens) == .comment)
        #expect(Self.kind(of: "0x1F", in: tokens) == .number)
        #expect(Self.kind(of: "// note", in: tokens) == .comment)
        #expect(Self.kind(of: "@MainActor", in: tokens) == .attribute)
        #expect(Self.kind(of: "\"a\\\"b\"", in: tokens) == .string)
        #expect(Self.kind(of: "print", in: tokens) == .builtin)
        #expect(Self.kind(of: "Int", in: tokens) == .type)
    }

    @Test func pythonTokens() {
        let tokens = Self.tokens("def f(x):\n    \"\"\"doc\nstring\"\"\"\n    return None # c\n@decorator\n", "python")
        #expect(Self.kind(of: "def", in: tokens) == .keyword)
        #expect(Self.kind(of: "\"\"\"doc\nstring\"\"\"", in: tokens) == .string)
        #expect(Self.kind(of: "None", in: tokens) == .builtin)
        #expect(Self.kind(of: "# c", in: tokens) == .comment)
        #expect(Self.kind(of: "@decorator", in: tokens) == .attribute)
    }

    @Test func cPreprocessorAndNumbers() {
        let tokens = Self.tokens("#include <stdio.h>\nint main() { return 1.5e3f; }", "c")
        #expect(Self.kind(of: "#include <stdio.h>", in: tokens) == .preprocessor)
        #expect(Self.kind(of: "int", in: tokens) == .keyword)
        #expect(Self.kind(of: "1.5e3f", in: tokens) == .number)
    }

    @Test func shellVariablesAndComments() {
        let tokens = Self.tokens("echo \"$HOME\" ${PATH} # done", "shell")
        #expect(Self.kind(of: "echo", in: tokens) == .builtin)
        #expect(Self.kind(of: "${PATH}", in: tokens) == .variable)
        #expect(Self.kind(of: "# done", in: tokens) == .comment)
    }

    @Test func markupTagsAttributesAndComments() {
        let tokens = Self.tokens("<!-- c --><a href=\"x\">&amp;</a>", "html")
        #expect(Self.kind(of: "<!-- c -->", in: tokens) == .comment)
        #expect(Self.kind(of: "<a", in: tokens) == .tag)
        #expect(Self.kind(of: "href", in: tokens) == .attributeName)
        #expect(Self.kind(of: "\"x\"", in: tokens) == .string)
        #expect(Self.kind(of: "&amp;", in: tokens) == .builtin)
    }

    @Test func caseInsensitiveLanguages() {
        let tokens = Self.tokens("SELECT name FROM t WHERE id = 1 -- c", "sql")
        #expect(Self.kind(of: "SELECT", in: tokens) == .keyword)
        #expect(Self.kind(of: "FROM", in: tokens) == .keyword)
        #expect(Self.kind(of: "-- c", in: tokens) == .comment)
    }

    @Test func diffLines() {
        let tokens = Self.tokens("--- a\n+++ b\n@@ -1 +1 @@\n-old\n+new\n", "diff")
        #expect(Self.kind(of: "+new", in: tokens) == .string)
        #expect(Self.kind(of: "-old", in: tokens) == .preprocessor)
        #expect(Self.kind(of: "@@ -1 +1 @@", in: tokens) == .attribute)
    }

    @Test func apostrophesInWordsAreNotStrings() {
        let tokens = Self.tokens("fn f<'a>(x: &'a str) {}", "rust")
        #expect(!tokens.contains { $0.1 == .string && $0.0.count > 3 })
    }

    @Test func unterminatedStringsStopAtTheLineEnd() {
        let tokens = Self.tokens("let s = \"open\nlet t = 1", "swift")
        #expect(Self.kind(of: "\"open", in: tokens) == .string)
        #expect(Self.kind(of: "let", in: tokens) == .keyword)
        #expect(tokens.filter { $0.0 == "let" }.count == 2)
    }

    @Test(arguments: [("main.swift", "swift"), ("a.py", "python"), ("Makefile", "makefile"), ("Dockerfile", "dockerfile"), ("x.tsx", "typescript"),
                      ("CMakeLists.txt", "cmake"), ("a.rb", "ruby"), ("q.sql", "sql"), ("x.yml", "yaml"), ("Cargo.lock", "toml"), ("a.kt", "kotlin"),
                      ("a.go", "go"), ("a.rs", "rust"), ("a.cs", "csharp"), ("a.java", "java"), ("x.hpp", "cpp"), ("a.m", "objc"), ("a.lua", "lua"),
                      (".zshrc", "shell"), ("a.ps1", "powershell"), ("a.bat", "batch"), ("a.css", "css"), ("a.scss", "scss"), ("a.hs", "haskell"),
                      ("a.ex", "elixir"), ("a.erl", "erlang"), ("a.clj", "clojure"), ("a.el", "lisp"), ("a.fs", "fsharp"), ("a.ml", "ocaml"),
                      ("a.vb", "vb"), ("a.asm", "asm"), ("a.patch", "diff"), ("a.graphql", "graphql"), ("a.proto", "protobuf"), ("main.tf", "hcl"),
                      ("a.zig", "zig"), ("a.tex", "latex"), ("a.dart", "dart"), ("a.jl", "julia"), ("a.r", "r"), ("a.php", "php"), ("a.pl", "perl"),
                      ("a.scala", "scala"), ("build.gradle", "groovy"), ("a.json", "json"), ("a.xml", "xml"), ("a.html", "html"), ("a.ini", "ini"),
                      ("a.nix", "nix"), (".vimrc", "vim"), ("a.md", "markdown"), ("a.less", "less"), ("a.gcode", "gcode")])
    func detectsLanguagesByName(name: String, id: String) {
        #expect(SyntaxLanguage.detect(fileName: name).id == id)
    }

    @Test func detectsLanguagesByShebangAndType() {
        #expect(SyntaxLanguage.detect(fileName: "tool", firstLine: "#!/usr/bin/env python3").id == "python")
        #expect(SyntaxLanguage.detect(fileName: "run", firstLine: "#!/bin/zsh -f").id == "shell")
        #expect(SyntaxLanguage.detect(fileName: "cli", firstLine: "#!/usr/bin/env node").id == "javascript")
        #expect(SyntaxLanguage.detect(fileName: "x.unknown", contentType: .swiftSource).id == "swift")
        #expect(SyntaxLanguage.detect(fileName: "notes.txt").isPlainText)
        #expect(LocalizationOverride.withLanguage("de") { SyntaxLanguage.plainText.displayName } == "Reiner Text")
    }

    @Test func largeTextsAreLimited() {
        let text = String(repeating: "let x = 1\n", count: 200_000)
        let tokens = SyntaxHighlighter.tokens(in: text, language: SyntaxLanguage.language(withID: "swift")!, limit: 1_000)
        #expect(tokens.allSatisfy { $0.location + $0.length <= 1_000 })
        let cancelled = SyntaxHighlighter.tokens(in: text, language: SyntaxLanguage.language(withID: "swift")!, isCancelled: { true })
        #expect(cancelled.count < 20_000)
    }

    @MainActor
    @Test func attributedStringUsesSystemColours() {
        let text = "let x = 1"
        let tokens = SyntaxHighlighter.tokens(in: text, language: SyntaxLanguage.language(withID: "swift")!)
        let attributed = SyntaxHighlighter.attributedString(text, tokens: tokens, font: .monospacedSystemFont(ofSize: 11, weight: .regular))
        #expect(attributed.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor == SyntaxTokenKind.keyword.color)
        #expect(attributed.attribute(.foregroundColor, at: 8, effectiveRange: nil) as? NSColor == SyntaxTokenKind.number.color)
    }
}
