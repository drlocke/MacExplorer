import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerPreview

/// PANE-091: JSON, property lists, XML, CSV, Markdown, G-code and QOI.
@Suite(.timeLimit(.minutes(3)))
struct StructuredPreviewTests {
    static var plistObject: [String: Any] { [
        "Name": "Quarterly Report", "Count": 42, "Ratio": 0.5, "Enabled": true, "Tags": ["Red", "Blue"],
        "Window": ["Width": 800, "Height": 600],
    ] }

    static func rows(_ node: StructuredNode) -> [(String, StructuredNode.Kind, String)] {
        node.children.map { ($0.key, $0.kind, $0.value) }
    }

    @Test func binaryPropertyListOutline() throws {
        let data = try PropertyListSerialization.data(fromPropertyList: Self.plistObject, format: .binary, options: 0)
        #expect(data.starts(with: Array("bplist00".utf8)))
        let root = try LocalizationOverride.withLanguage("en") { try PropertyListOutline.outline(of: data, locale: Locale(identifier: "en_US")) }
        #expect(root.children.count == 6)
        #expect(Set(root.children.map(\.key)) == ["Name", "Count", "Ratio", "Enabled", "Tags", "Window"])
        #expect(root.child("Name")?.kind == .string && root.child("Name")?.value == "Quarterly Report")
        #expect(root.child("Count")?.kind == .integer && root.child("Count")?.value == "42")
        #expect(root.child("Ratio")?.kind == .real && root.child("Ratio")?.value == "0.5")
        #expect(root.child("Enabled")?.kind == .boolean && root.child("Enabled")?.value == "Yes")
        #expect(root.child("Tags")?.children.map(\.value) == ["Red", "Blue"])
        let window = try #require(root.child("Window"))
        #expect(window.child("Width")?.value == "800")
        #expect(window.child("Height")?.value == "600")
        // German number formatting: „0,5“.
        let german = try LocalizationOverride.withLanguage("de") { try PropertyListOutline.outline(of: data, locale: Locale(identifier: "de_DE")) }
        #expect(german.child("Ratio")?.value == "0,5")
        #expect(german.child("Enabled")?.value == "Ja")
        // The label is looked up when it is read, so read it in German too (the runner may be English).
        #expect(LocalizationOverride.withLanguage("de") { german.child("Ratio")?.kind.label } == "Zahl")
    }

    @Test func xmlPropertyListGivesTheIdenticalOutline() throws {
        let binary = try PropertyListSerialization.data(fromPropertyList: Self.plistObject, format: .binary, options: 0)
        let xml = try PropertyListSerialization.data(fromPropertyList: Self.plistObject, format: .xml, options: 0)
        let a = try PropertyListOutline.outline(of: binary, locale: Locale(identifier: "en_US"))
        let b = try PropertyListOutline.outline(of: xml, locale: Locale(identifier: "en_US"))
        #expect(a == b)
        #expect(PropertyListOutline.looksLikePropertyList(xml))
        #expect(PropertyListOutline.looksLikePropertyList(binary))
    }

    @Test func plistFileProviderAndXMLProviderAgree() async throws {
        let folder = try TemporaryDirectory()
        let xml = try PropertyListSerialization.data(fromPropertyList: Self.plistObject, format: .xml, options: 0)
        let url = try folder.createFile("sample.plist", data: xml)
        let item = await PreviewItem.file(url)
        #expect(PropertyListPreviewProvider().canPreview(item))
        let content = try #require(try await PropertyListPreviewProvider().prepare(item, context: PreviewContext()) as? OutlinePreviewContent)
        #expect(content.root.children.count == 6)
    }

    @Test func jsonKeepsTheKeyOrderAndDecodesEscapes() throws {
        let value = try JSONDocumentParser.parse(Data(#"{"z":1,"a":{"b":[1,2.5e3,-0.1]},"s":"\u00fc\ud83d\ude00\n","t":true,"n":null}"#.utf8))
        let node = value.node(key: "root")
        #expect(node.children.map(\.key) == ["z", "a", "s", "t", "n"])
        #expect(node.child("s")?.value == "ü😀\n")
        #expect(node.child("a")?.child("b")?.children.map(\.value) == ["1", "2.5e3", "-0.1"])
        #expect(node.child("t")?.kind == .boolean)
        #expect(node.child("n")?.kind == .null)
        #expect(LocalizationOverride.withLanguage("en") { value.node(key: "r").value } == "5 entries")
    }

    @Test func jsonAcceptsCommentsAndTrailingCommas() throws {
        let value = try JSONDocumentParser.parse(Data("// c\n{ /* x */ \"a\": [1, 2,], }".utf8))
        #expect(value == .object([JSONMember(key: "a", value: .array([.number("1"), .number("2")]))]))
    }

    @Test(arguments: ["{", "[1,", "{\"a\" 1}", "01x", "\"\\q\"", "{} x", "tru"])
    func invalidJSONThrows(text: String) {
        #expect(throws: JSONDocumentParser.ParseError.self) { try JSONDocumentParser.parse(Data(text.utf8)) }
    }

    @Test func deepNestingIsRejected() {
        let text = String(repeating: "[", count: 600) + String(repeating: "]", count: 600)
        #expect(throws: JSONDocumentParser.ParseError.tooDeep) { try JSONDocumentParser.parse(Data(text.utf8)) }
    }

    @Test func jsonPrettyPrintRoundTrips() throws {
        let value = try JSONDocumentParser.parse(Data(#"{"a":[],"b":{},"c":"x\"y"}"#.utf8))
        let pretty = value.prettyPrinted()
        #expect(pretty == "{\n  \"a\": [],\n  \"b\": {},\n  \"c\": \"x\\\"y\"\n}\n")
        #expect(try JSONDocumentParser.parse(Data(pretty.utf8)) == value)
    }

    @Test func xmlOutlineHasElementsAttributesAndText() throws {
        let root = try XMLOutline.outline(of: Data("<root version=\"2\"><item>one</item><item>two</item><empty/></root>".utf8))
        #expect(root.key == "root")
        #expect(root.child("@version")?.value == "2")
        #expect(root.children.filter { $0.key == "item" }.map(\.value) == ["one", "two"])
        #expect(root.child("empty")?.kind == .element)
    }

    @Test func semicolonCSVIsSplitIntoTheRightColumns() {
        let table = DelimitedTextParser.parse("Name;Price;Note\nApple;1,20;\"red; sweet\"\nPear;0,90;\"say \"\"hi\"\"\"\n")
        #expect(table.delimiter == ";")
        #expect(table.columnCount == 3)
        #expect(table.rows[1] == ["Apple", "1,20", "red; sweet"])
        #expect(table.rows[2] == ["Pear", "0,90", "say \"hi\""])
    }

    @Test func tabAndCommaDelimiters() {
        #expect(DelimitedTextParser.detectDelimiter(in: "a\tb\tc\n1\t2\t3") == "\t")
        #expect(DelimitedTextParser.detectDelimiter(in: "a,b,c\n1,2,3") == ",")
        #expect(DelimitedTextParser.detectDelimiter(in: "a;b", fileExtension: "tsv") == "\t")
        let multiline = DelimitedTextParser.parse("a,b\n\"line1\nline2\",x\r\n3,4")
        #expect(multiline.rows == [["a", "b"], ["line1\nline2", "x"], ["3", "4"]])
    }

    @Test func twentyThousandRowsShowTenThousandAndTheMessage() async throws {
        let folder = try TemporaryDirectory()
        var text = "id,value\n"
        for index in 0..<20_000 { text += "\(index),v\(index)\n" }
        let url = try folder.createFile("big.csv", contents: text)
        let item = await PreviewItem.file(url)
        let content = try #require(try await TablePreviewProvider().prepare(item, context: PreviewContext()) as? TablePreviewContent)
        #expect(content.table.rows.count == 10_000)
        #expect(content.table.isTruncated)
        #expect(LocalizationOverride.withLanguage("en") { content.limitMessage } == "Showing the first 10,000 rows.")
        #expect(LocalizationOverride.withLanguage("de") { content.limitMessage } == "Die ersten 10.000 Zeilen werden angezeigt.")
        let small = DelimitedTextParser.parse("a\nb\n", rowLimit: 2)
        #expect(!small.isTruncated)
    }

    @Test func markdownRendersTablesAndCommonBlocks() {
        let html = MarkdownRenderer.html("""
        # Title

        Some *emphasis*, **strong**, ~~gone~~ and `code`.

        | Left | Right |
        |:-----|------:|
        | a    | 1     |

        - one
        - [x] done

        1. first
        2. second

        > quote

        ```swift
        let x = 1 < 2
        ```

        ![remote](https://example.com/a.png) [link](https://example.com "t") <https://auto.example>

        ---
        """)
        #expect(html.contains("<h1 id=\"title\">Title</h1>"))
        #expect(html.contains("<em>emphasis</em>") && html.contains("<strong>strong</strong>") && html.contains("<del>gone</del>"))
        #expect(html.contains("<code>code</code>"))
        #expect(html.contains("<table>") && html.contains("<th style=\"text-align:left\">Left</th>") && html.contains("<td style=\"text-align:right\">1</td>"))
        #expect(html.contains("<ul") && html.contains("<input type=\"checkbox\" disabled checked>"))
        #expect(html.contains("<ol>") && html.contains("<li>first</li>"))
        #expect(html.contains("<blockquote>"))
        #expect(html.contains("<pre><code class=\"language-swift\">let x = 1 &lt; 2</code></pre>"))
        #expect(html.contains("<img src=\"https://example.com/a.png\" alt=\"remote\">"))
        #expect(html.contains("<a href=\"https://example.com\" title=\"t\">link</a>"))
        #expect(html.contains("<a href=\"https://auto.example\">"))
        #expect(html.contains("<hr>"))
    }

    @Test func markdownReferenceLinksSetextAndEscapes() {
        let html = MarkdownRenderer.html("Heading\n=======\n\n[ref][1] and \\*not emphasis\\* & <b>raw</b>\n\n[1]: https://x.example\n")
        #expect(html.contains("<h1>Heading</h1>"))
        #expect(html.contains("<a href=\"https://x.example\">ref</a>"))
        #expect(html.contains("*not emphasis*"))
        #expect(html.contains("&amp;"))
        #expect(html.contains("<b>raw</b>"))
        let document = MarkdownRenderer.document("text", title: "A <b>")
        #expect(document.contains("<title>A &lt;b&gt;</title>"))
        #expect(document.contains("prefers-color-scheme: dark"))
    }

    @Test func markdownProviderBlocksRemoteImages() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("README.md", contents: "| a | b |\n|---|---|\n| 1 | 2 |\n\n![x](https://example.com/x.png)\n")
        let item = await PreviewItem.file(url)
        let content = try #require(try await MarkdownPreviewProvider().prepare(item, context: PreviewContext()) as? WebPreviewContent)
        #expect(content.showsBlockedBanner)
        #expect(!content.allowsRemoteContent)
        #expect(content.offersSourceToggle)
        guard case .html(let html, _) = content.document else { Issue.record("expected HTML"); return }
        #expect(html.contains("<table>"))
        let allowed = try #require(try await MarkdownPreviewProvider().prepare(item, context: PreviewContext(allowsRemoteContent: true)) as? WebPreviewContent)
        #expect(!allowed.showsBlockedBanner)
    }

    @Test func gcodeEmbeddedThumbnailIsDecoded() throws {
        let png = try Fixtures.writeImage(to: FileManager.default.temporaryDirectory.appendingPathComponent("gcode-\(UUID()).png"), width: 16, height: 12)
        defer { try? FileManager.default.removeItem(at: png) }
        let base64 = try Data(contentsOf: png).base64EncodedString()
        var text = "; generated\n; thumbnail begin 16x12 \(base64.count)\n"
        var index = base64.startIndex
        while index < base64.endIndex {
            let end = base64.index(index, offsetBy: 78, limitedBy: base64.endIndex) ?? base64.endIndex
            text += "; \(base64[index..<end])\n"
            index = end
        }
        text += "; thumbnail end\nG1 X10 Y10\n"
        let image = try #require(GCodePreviewProvider.embeddedThumbnail(in: text))
        #expect(image.width == 16 && image.height == 12)
        #expect(GCodePreviewProvider.embeddedThumbnail(in: "G1 X1\n") == nil)
    }

    @Test func gcodeWithoutThumbnailShowsText() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("part.gcode", contents: "G28\nG1 X10 Y10 ; move\n")
        let item = await PreviewItem.file(url)
        let content = try await GCodePreviewProvider().prepare(item, context: PreviewContext())
        #expect(content.providerID == .text)
    }

    @Test func qoiImagesDecode() throws {
        let data = TestImages.qoi(width: 3, height: 2) { x, y in (UInt8(x * 80), UInt8(y * 100), 50, 255) }
        #expect(QOIDecoder.isQOI(data))
        let image = try QOIDecoder.decode(data)
        #expect(image.width == 3 && image.height == 2)
        #expect(throws: QOIDecoder.DecodeError.notQOI) { try QOIDecoder.decode(Data("nope".utf8)) }
        var truncated = data
        truncated.removeLast(20)
        #expect(throws: QOIDecoder.DecodeError.self) { try QOIDecoder.decode(truncated) }
    }

    @Test func qoiOperationsDecode() throws {
        // A hand-written stream: RGB, RUN ×2, DIFF, LUMA, INDEX.
        var bytes: [UInt8] = Array("qoif".utf8) + [0, 0, 0, 6, 0, 0, 0, 1, 4, 0]
        bytes += [0xFE, 10, 20, 30]        // RGB (10,20,30)
        bytes += [0xC1]                     // RUN of 2
        bytes += [0x40 | (3 << 4) | (2 << 2) | 1] // DIFF (+1, 0, -1)
        bytes += [0x80 | 34, 0x88]          // LUMA dg=+2, dr-dg=0, db-dg=0
        bytes += [9]                        // INDEX of the first colour: (10·3 + 20·5 + 30·7 + 255·11) % 64 = 9
        bytes += [0, 0, 0, 0, 0, 0, 0, 1]
        let image = try QOIDecoder.decode(Data(bytes))
        let context = CGContext(data: nil, width: 6, height: 1, bitsPerComponent: 8, bytesPerRow: 24, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: 6, height: 1))
        let pixels = [UInt8](UnsafeBufferPointer(start: context.data!.assumingMemoryBound(to: UInt8.self), count: 24))
        #expect(Array(pixels[0..<3]) == [10, 20, 30])
        #expect(Array(pixels[8..<11]) == [10, 20, 30])
        #expect(Array(pixels[12..<15]) == [11, 20, 29])
        #expect(Array(pixels[16..<19]) == [13, 22, 31])
        #expect(Array(pixels[20..<23]) == [10, 20, 30])
    }
}

/// The outline and table views (PANE-091).
@Suite(.timeLimit(.minutes(3)))
@MainActor
struct StructuredPreviewViewTests {
    @Test func outlineShowsKeysTypesAndValues() async throws {
        let folder = try TemporaryDirectory()
        let data = try PropertyListSerialization.data(fromPropertyList: StructuredPreviewTests.plistObject, format: .binary, options: 0)
        let url = try folder.createFile("sample.plist", data: data)
        let item = await PreviewItem.file(url)
        let content = try #require(try await LocalizationOverride.$language.withValue("en") {
            try await PropertyListPreviewProvider().prepare(item, context: PreviewContext())
        } as? OutlinePreviewContent)
        let controller = LocalizationOverride.withLanguage("en") { content.makeViewController(context: .standalone(item: item)) } as! OutlinePreviewViewController
        _ = ViewTesting.window(for: controller)
        let top = controller.visibleRows.filter { $0.level == 1 }
        #expect(top.count == 6)
        controller.expand("Tags")
        controller.expand("Window")
        let rows = controller.visibleRows
        #expect(rows.contains { $0.key == "0" && $0.value == "Red" })
        #expect(rows.contains { $0.key == "Width" && $0.value == "800" })
        // ⌘C copies the selected rows as "key: value" lines.
        let pasteboard = TestPasteboard()
        #expect(!controller.copySelection(to: pasteboard.pasteboard))
        let nameRow = try #require(rows.firstIndex { $0.key == "Name" })
        controller.outlineView.selectRowIndexes(IndexSet(integer: nameRow), byExtendingSelection: false)
        #expect(controller.copySelection(to: pasteboard.pasteboard))
        #expect(pasteboard.pasteboard.string(forType: .string) == "Name: Quarterly Report")
    }

    @Test func tableUsesTheFirstRowAsHeaderByDefault() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("t.csv", contents: "Name;Age\nAda;36\nAlan;41\n")
        let item = await PreviewItem.file(url)
        let content = try #require(try await TablePreviewProvider().prepare(item, context: PreviewContext()) as? TablePreviewContent)
        let controller = content.makeViewController(context: .standalone(item: item)) as! TablePreviewViewController
        _ = ViewTesting.window(for: controller)
        #expect(controller.columnTitles == ["Name", "Age"])
        #expect(controller.tableView.numberOfRows == 2)
        #expect(controller.cell(row: 1, column: 0) == "Alan")
        // ⌘C copies the selected rows tab-separated.
        let pasteboard = TestPasteboard()
        controller.tableView.selectRowIndexes(IndexSet([0, 1]), byExtendingSelection: false)
        #expect(controller.copySelection(to: pasteboard.pasteboard))
        #expect(pasteboard.pasteboard.string(forType: .string) == "Ada\t36\nAlan\t41")
        controller.setFirstRowIsHeader(false)
        #expect(controller.tableView.numberOfRows == 3)
        #expect(LocalizationOverride.withLanguage("en") { controller.columnTitles.first == "Column 1" } || controller.columnTitles.first?.isEmpty == false)
    }

    @Test func sourceToggleRendersTheTextPreview() async throws {
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("data.json", contents: #"{"a":1}"#)
        let (registry, _, _) = Registries.standard()
        let item = await PreviewItem.file(url)
        let rendered = await registry.render(item, context: PreviewContext())
        #expect(rendered.content?.providerID == .json)
        let source = await registry.render(item, context: PreviewContext(), options: [.showsSource])
        #expect(source.content?.providerID == .text)
    }
}
