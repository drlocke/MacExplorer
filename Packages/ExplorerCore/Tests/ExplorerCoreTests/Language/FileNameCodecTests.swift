import Foundation
import Testing
@testable import ExplorerCore

/// The display/POSIX name rule (NAV-G001 … NAV-G003).
@Suite("File name codec")
struct FileNameCodecTests {
    @Test func examples() {
        #expect(FileNameCodec.display(fromPOSIX: "AC:DC.txt") == "AC/DC.txt")
        #expect(FileNameCodec.posix(fromDisplay: "AC/DC Live.txt") == "AC:DC Live.txt")
        #expect(FileNameCodec.display(":") == "/")
        #expect(FileNameCodec.display(fromPOSIX: "a::b.txt") == "a//b.txt")
        #expect(FileNameCodec.display(fromPOSIX: "plain.txt") == "plain.txt")
        #expect(FileNameCodec.posix(fromDisplay: "2025/26 Budget") == "2025:26 Budget")
        let codec = FileNameCodec()
        #expect(codec.display("Q1:Q2 Folder") == "Q1/Q2 Folder")
        #expect(codec.posix(fromDisplay: "Q1/Q2 Folder") == "Q1:Q2 Folder")
        #expect(codec.display(fromPOSIX: "x:y") == "x/y")
    }

    @Test func propertyRoundTrip() {
        var generator = SystemRandomNumberGenerator()
        let alphabet = Array("ab:/ .é😀-_") + ["e\u{0301}"]
        for _ in 0..<1_000 {
            let length = Int.random(in: 0...20, using: &generator)
            let text = String((0..<length).map { _ in alphabet.randomElement(using: &generator) ?? "a" })
            let posix = FileNameCodec.posix(fromDisplay: text)
            let display = FileNameCodec.display(fromPOSIX: text)
            #expect(!posix.contains("/"))
            #expect(!display.contains(":"))
            #expect(FileNameCodec.posix(fromDisplay: FileNameCodec.display(fromPOSIX: posix)) == posix)
            #expect(FileNameCodec.display(fromPOSIX: FileNameCodec.posix(fromDisplay: display)) == display)
            #expect(posix.utf8.count == text.utf8.count)
        }
    }

    @Test func urlsAndPaths() {
        let folder = URL(fileURLWithPath: "/Users/alex/Music", isDirectory: true)
        let file = FileNameCodec.appending(displayName: "AC/DC.txt", to: folder)
        #expect(file.lastPathComponent == "AC:DC.txt")
        #expect(file.deletingLastPathComponent().path(percentEncoded: false) == "/Users/alex/Music/")
        #expect(FileNameCodec.posixPath(of: file) == "/Users/alex/Music/AC:DC.txt")
        #expect(FileNameCodec.displayName(of: file) == "AC/DC.txt")
        #expect(FileNameCodec.displayName(of: URL(fileURLWithPath: "/")) == "/")
        #expect(FileNameCodec.displayComponents(ofPOSIXPath: "/Users/alex/Q1:Q2 Folder") == ["Users", "alex", "Q1/Q2 Folder"])
        #expect(FileNameCodec.displayPath(["Music", "AC/DC"]) == "Music › AC/DC")
        let nested = FileNameCodec.appending(displayName: "Q1/Q2 Folder", to: folder, isDirectory: true)
        #expect(nested.hasDirectoryPath)
        #expect(nested.lastPathComponent == "Q1:Q2 Folder")
    }
}
