import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// PANE-083: encodings, line endings, limits, binary files, highlighting, formatting and the
/// text view's keyboard behaviour (A11Y-G049).
@Suite(.timeLimit(.minutes(3)))
struct TextPreviewTests {
    static func prepare(_ url: URL, settings: PreviewSettings = PreviewSettings()) async throws -> any PreviewContent {
        let item = await PreviewItem.file(url)
        return try await TextPreviewProvider().prepare(item, context: PreviewContext(settings: settings))
    }

    static let utf8Bytes: [UInt8] = [0x47, 0x72, 0xC3, 0xBC, 0xC3, 0x9F, 0x65, 0x20, 0xE2, 0x82, 0xAC, 0x0A, 0xE6, 0x97, 0xA5, 0xE6, 0x9C, 0xAC,
                                     0xE8, 0xAA, 0x9E, 0x20, 0xF0, 0x9F, 0x98, 0x80, 0x0A]

    @Test func utf8FixtureDecodesExactly() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("utf8.txt", data: Data(Self.utf8Bytes))
        let content = try #require(try await Self.prepare(url) as? TextPreviewContent)
        #expect(content.text == "Grüße €\n日本語 😀\n")
        #expect(!content.text.contains("\u{FFFD}") && !content.text.contains("\u{FEFF}"))
        #expect(content.encoding.displayName == "UTF-8")
        #expect(content.lineEnding == .lf)
        #expect(content.lineCount == 2)
        #expect(content.language.isPlainText)
        let header = LocalizationOverride.withLanguage("en") { content.headerSegments }
        #expect(header == ["Plain Text", "UTF-8", "LF", "2 lines"])
        #expect(LocalizationOverride.withLanguage("de") { content.headerSegments } == ["Reiner Text", "UTF-8", "LF", "2 Zeilen"])
    }

    @Test(arguments: [("utf16le-bom.txt", [UInt8](arrayLiteral: 0xFF, 0xFE), true), ("utf16be-bom.txt", [UInt8](arrayLiteral: 0xFE, 0xFF), false)])
    func utf16FixturesWithByteOrderMark(name: String, bom: [UInt8], littleEndian: Bool) async throws {
        let folder = try TemporaryDirectory()
        let text = "Grüße €\r\n日本語 😀\r\n"
        let body = littleEndian ? text.data(using: .utf16LittleEndian)! : text.data(using: .utf16BigEndian)!
        let url = try folder.createFile(name, data: Data(bom) + body)
        let content = try #require(try await Self.prepare(url) as? TextPreviewContent)
        #expect(content.text == "Grüße €\n日本語 😀\n")
        #expect(content.text.unicodeScalars.first != "\u{FEFF}")
        #expect(content.encoding.displayName == "UTF-16")
        #expect(content.lineEnding == .crlf)
        #expect(content.lineCount == 2)
    }

    @Test func windows1252FixtureDecodesTheEuroSign() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("windows-1252.txt", data: Data([0x47, 0x72, 0xFC, 0xDF, 0x65, 0x20, 0x80, 0x0D]))
        let content = try #require(try await Self.prepare(url) as? TextPreviewContent)
        #expect(content.text == "Grüße €\n")
        #expect(!content.text.unicodeScalars.contains("\u{0080}"))
        #expect(content.encoding.displayName == "Windows-1252")
        #expect(content.lineEnding == .cr)
        #expect(content.lineCount == 1)
    }

    @Test func textEncodingAttributeIsHonoured() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("roman.txt", data: Data([0x8A, 0x20, 0x61])) // "ä a" in Mac OS Roman
        let value = "macintosh;0"
        _ = value.withCString { setxattr(url.path, FileProbe.textEncodingAttribute, $0, strlen($0), 0, 0) }
        let content = try #require(try await Self.prepare(url) as? TextPreviewContent)
        #expect(content.text == "ä a")
        #expect(content.encoding == .macRoman)
    }

    @Test func largeLogsAreTruncatedToTwoMegabytesWithTheMessage() async throws {
        let folder = try TemporaryDirectory()
        let line = String(repeating: "log line with some text ", count: 4) + "\n"
        var data = Data()
        while data.count < 45 * 1024 * 1024 { data.append(Data(line.utf8)) }
        let url = try folder.createFile("big.log", data: data)
        let content = try #require(try await Self.prepare(url) as? TextPreviewContent)
        #expect(content.isTruncated)
        #expect(content.shownBytes == 2 * 1024 * 1024)
        #expect(content.totalBytes == Int64(data.count))
        let en = SizeFormatter(locale: Locale(identifier: "en_US")), de = SizeFormatter(locale: Locale(identifier: "de_DE"))
        let english = try #require(LocalizationOverride.withLanguage("en") { content.truncationMessage(sizeFormatter: en) })
        #expect(english == "Preview truncated: showing the first \(en.string(fromByteCount: 2 * 1024 * 1024)) of \(en.string(fromByteCount: Int64(data.count))). Open the file to see everything.")
        #expect(english.contains("2") && english.contains("45"))
        let german = try #require(LocalizationOverride.withLanguage("de") { content.truncationMessage(sizeFormatter: de) })
        #expect(german == "Vorschau gekürzt: Die ersten \(de.string(fromByteCount: 2 * 1024 * 1024)) von \(de.string(fromByteCount: Int64(data.count))) werden angezeigt. Öffne die Datei, um alles zu sehen.")
    }

    @Test func binaryFilesShowAHexDump() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("data.txt", data: Data([0x48, 0x65, 0x6C, 0x6C, 0x6F, 0x00, 0x01, 0x02] + [UInt8](repeating: 0x41, count: 30)))
        let content = try #require(try await Self.prepare(url) as? HexPreviewContent)
        #expect(content.rowCount == 3)
        #expect(HexDump.offset(ofRow: 1) == "00000010")
        #expect(HexDump.hex(content.data, row: 0).hasPrefix("48 65 6c 6c 6f 00 01 02  41"))
        #expect(HexDump.ascii(content.data, row: 0) == "Hello...AAAAAAAA")
        #expect(HexDump.line(content.data, row: 0).hasPrefix("00000000  48 65"))
    }

    @Test func swiftAndPythonAreHighlighted() async throws {
        let folder = try TemporaryDirectory()
        let swift = try folder.createFile("main.swift", contents: "import Foundation\n// comment\nlet value: Int = 42\nprint(\"hi\")\n")
        let content = try #require(try await Self.prepare(swift) as? TextPreviewContent)
        #expect(content.language.name == "Swift")
        let kinds = Set(content.tokens.map(\.kind))
        #expect(kinds.isSuperset(of: [.keyword, .comment, .number, .string, .type, .builtin]))
        let python = try folder.createFile("script", contents: "#!/usr/bin/env python3\ndef f(x):\n    return 'x' # done\n")
        let pythonContent = try #require(try await Self.prepare(python) as? TextPreviewContent)
        #expect(pythonContent.language.name == "Python")
        #expect(pythonContent.tokens.contains { $0.kind == .keyword })
    }

    @Test func jsonCanBeFormatted() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("data.json", contents: #"{"b":1,"a":[true,null,"x"]}"#)
        let content = try #require(try await Self.prepare(url) as? TextPreviewContent)
        #expect(content.formatKind == .json)
        let pretty = try #require(TextPreviewContent.formatted(content.text, kind: .json))
        #expect(pretty == "{\n  \"b\": 1,\n  \"a\": [\n    true,\n    null,\n    \"x\"\n  ]\n}\n")
    }

    @Test func xmlCanBeFormatted() throws {
        let pretty = try #require(TextPreviewContent.formatted("<a><b>1</b></a>", kind: .xml))
        #expect(pretty.contains("\n"))
        #expect(pretty.contains("<b>1</b>"))
    }

    @Test func providerTakesTextAndSourceButNotRichText() {
        let provider = TextPreviewProvider()
        for name in ["a.txt", "b.swift", "c.py", "d.log", "Makefile", "README", "e.yaml", "f.json", ".zshrc", "g.ini"] {
            #expect(provider.canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/\(name)"))), "\(name)")
        }
        for name in ["a.rtf", "b.html", "c.docx", "d.png", "e.bin"] {
            #expect(!provider.canPreview(PreviewItem(url: URL(fileURLWithPath: "/tmp/\(name)"))), "\(name)")
        }
    }

    @Test func noLocksAndNoOpenDescriptorsAfterRendering() async throws {
        // PANE-099: rename, move and delete succeed while shown; no descriptor stays open.
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("shown.txt", contents: "content")
        _ = try await Self.prepare(url)
        let lsof = (try? Fixtures.run("/usr/sbin/lsof", ["-p", String(ProcessInfo.processInfo.processIdentifier)])) ?? ""
        #expect(!lsof.contains(url.path))
        let renamed = folder.url("renamed.txt")
        try FileManager.default.moveItem(at: url, to: renamed)
        let moved = try folder.createFolder("Sub").appendingPathComponent("moved.txt")
        try FileManager.default.moveItem(at: renamed, to: moved)
        try FileManager.default.removeItem(at: moved)
    }
}

/// The text view (PANE-083, PANE-098, A11Y-G049).
@MainActor
@Suite(.timeLimit(.minutes(3)), .serialized)
struct TextPreviewViewTests {
    static func controller(text: String, name: String = "a.json") async throws -> (TextPreviewViewController, NSWindow, TemporaryDirectory) {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile(name, contents: text)
        let item = await PreviewItem.file(url)
        let content = try #require(try await TextPreviewProvider().prepare(item, context: PreviewContext()) as? TextPreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item)) as! TextPreviewViewController
        let window = ViewTesting.window(for: controller)
        return (controller, window, folder)
    }

    @Test func showsTheTextReadOnly() async throws {
        let (controller, _, _) = try await Self.controller(text: "line 1\nline 2\n", name: "a.txt")
        #expect(controller.displayedText == "line 1\nline 2\n")
        #expect(!controller.textView.isEditable)
        #expect(controller.textView.isSelectable)
        #expect(controller.textView.textLayoutManager != nil) // TextKit 2
        #expect(controller.textView.textStorage?.attribute(.font, at: 0, effectiveRange: nil) as? NSFont == TextPreviewViewController.font)
    }

    @Test func selectAllAndCopyCopyTheText() async throws {
        let (controller, window, _) = try await Self.controller(text: "copy me", name: "a.txt")
        window.makeFirstResponder(controller.textView)
        controller.textView.selectAll(nil)
        // ⌘C writes the selection with the view's writable types (a plain-text view offers only
        // the legacy string type, which the pasteboard bridges to `.string`).
        let pasteboard = TestPasteboard()
        #expect(controller.textView.writeSelection(to: pasteboard.pasteboard, types: controller.textView.writablePasteboardTypes))
        #expect(pasteboard.pasteboard.string(forType: .string) == "copy me")
    }

    @Test func tabMovesToTheNextKeyViewWithoutInsertingATab() async throws {
        let (controller, window, _) = try await Self.controller(text: "text", name: "a.txt")
        let other = FocusableView(frame: NSRect(x: 0, y: 0, width: 10, height: 10))
        controller.view.addSubview(other)
        controller.textView.nextKeyView = other
        window.makeFirstResponder(controller.textView)
        controller.textView.keyDown(with: ViewTesting.key(48, characters: "\t", window: window))
        #expect(window.firstResponder === other)
        #expect(controller.displayedText == "text")
        window.makeFirstResponder(controller.textView)
        controller.textView.insertTab(nil)
        #expect(window.firstResponder === other)
        #expect(controller.displayedText == "text")
    }

    @Test func formatToggleRestoresTheOriginal() async throws {
        let (controller, _, _) = try await Self.controller(text: #"{"a":1}"#)
        #expect(controller.formatToggle != nil)
        await withCheckedContinuation { continuation in controller.setFormatted(true) { continuation.resume() } }
        #expect(controller.displayedText == "{\n  \"a\": 1\n}\n")
        await withCheckedContinuation { continuation in controller.setFormatted(false) { continuation.resume() } }
        #expect(controller.displayedText == #"{"a":1}"#)
    }

    @Test func lineNumbersAndWrappingToggle() async throws {
        let (controller, _, _) = try await Self.controller(text: "a\nb\nc\n", name: "a.txt")
        TextPreviewOptions.showsLineNumbers = false
        controller.lineNumbersToggle.state = .on
        controller.toggleLineNumbers(controller.lineNumbersToggle)
        #expect(controller.scrollView.rulersVisible)
        let ruler = try #require(controller.scrollView.verticalRulerView as? LineNumberRulerView)
        #expect(ruler.lineStarts == [0, 2, 4, 6])
        #expect(ruler.line(forOffset: 3) == 2)
        controller.lineNumbersToggle.state = .off
        controller.toggleLineNumbers(controller.lineNumbersToggle)
        #expect(!controller.scrollView.rulersVisible)
        controller.wrapToggle.state = .off
        controller.toggleWrap(controller.wrapToggle)
        #expect(controller.scrollView.hasHorizontalScroller)
        controller.wrapToggle.state = .on
        controller.toggleWrap(controller.wrapToggle)
        #expect(!controller.scrollView.hasHorizontalScroller)
    }

    @Test func truncatedFilesShowTheBanner() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("big.txt", data: Data(repeating: 0x61, count: 40_000))
        let item = await PreviewItem.file(url)
        let content = try #require(try await TextPreviewProvider().prepare(item, context: PreviewContext(settings: PreviewSettings(textByteLimit: 10_000))) as? TextPreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item))
        _ = ViewTesting.window(for: controller)
        #expect(ViewTesting.subviews(of: PreviewBannerView.self, in: controller.view).count == 1)
    }

    @Test func hexViewListsRows() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("bin.txt", data: Data([0, 1, 2, 3] + [UInt8](repeating: 0x42, count: 60)))
        let item = await PreviewItem.file(url)
        let content = try #require(try await TextPreviewProvider().prepare(item, context: PreviewContext()) as? HexPreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item)) as! HexPreviewViewController
        _ = ViewTesting.window(for: controller)
        #expect(controller.tableView.numberOfRows == 4)
        #expect(controller.tableView.numberOfColumns == 3)
        // ⌘C copies the selected rows as dump lines.
        let pasteboard = TestPasteboard()
        #expect(!controller.copySelection(to: pasteboard.pasteboard))
        controller.tableView.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
        #expect(controller.copySelection(to: pasteboard.pasteboard))
        let lines = pasteboard.pasteboard.string(forType: .string)?.components(separatedBy: "\n") ?? []
        #expect(lines.count == 2)
        #expect(lines.first == "00000000  00 01 02 03 42 42 42 42  42 42 42 42 42 42 42 42   |....BBBBBBBBBBBB|")
        #expect(lines.last?.hasPrefix("00000010  42") == true)
    }
}
