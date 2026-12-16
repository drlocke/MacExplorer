import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The Finder-compatible AppleScript dictionary (MAC-G060), run in-process with
    /// `NSAppleScript`. The scripts address `current application` (this test host, never another
    /// copy of MacExplorer, never a launch) with Finder's four-character codes; the terminology of
    /// `MacExplorer.sdef` is checked by compiling the same statements against the bundle.
    @Suite(.timeLimit(.minutes(2))) struct AppleScriptE2ETests {
        /// Runs a script and returns its result.
        @discardableResult
        func run(_ source: String) throws -> NSAppleEventDescriptor {
            let script = try #require(NSAppleScript(source: source))
            var error: NSDictionary?
            let result = script.executeAndReturnError(&error)
            if let error { Issue.record("\(source): \(error)") }
            return result
        }

        /// The file URLs of a result (a file, an alias or a list of them).
        func urls(_ descriptor: NSAppleEventDescriptor) -> [URL] {
            AppleEventHandler.fileURLs(in: descriptor).map(\.standardizedFileURL)
        }

        func path(_ url: URL) -> String { ScriptActions.canonicalPath(url) }

        /// A fixture served by the app delegate with a window on Documents.
        func fixture() async throws -> (AppTestFixture, WindowModel, TabModel, URL) {
            let fixture = try await AppTestFixture.make()
            try fixture.adoptInDelegate()
            let documents = try fixture.folder("Documents")
            try fixture.file("Documents/report.txt")
            try fixture.file("Documents/notes.txt")
            let (window, tab) = try await fixture.openKeyWindow(at: documents)
            return (fixture, window, tab, documents)
        }

        @Test func theDictionaryDeclaresFindersCodes() throws {
            let info = try #require(Bundle.main.infoDictionary)
            #expect(info["NSAppleScriptEnabled"] as? Bool == true)
            let name = try #require(info["OSAScriptingDefinition"] as? String)
            let sdef = try #require(Bundle.main.url(forResource: (name as NSString).deletingPathExtension, withExtension: "sdef"))
            let text = try String(contentsOf: sdef, encoding: .utf8)
            for code in ["code=\"sele\"", "code=\"pins\"", "code=\"home\"", "code=\"desk\"", "code=\"sdsk\"", "code=\"brow\"", "code=\"cwin\"", "code=\"fvtg\"",
                         "code=\"pvew\"", "code=\"miscmvis\"", "code=\"miscslct\"", "code=\"corecrel\"", "code=\"aevtodoc\"", "code=\"alst\""] {
                #expect(text.contains(code), "the dictionary declares \(code)")
            }
            // The terminology compiles against the bundle (nothing is sent or launched).
            let bundle = Bundle.main.bundleURL.path(percentEncoded: false)
            let source = """
            tell application "\(bundle)"
                get POSIX path of (target of front window as alias)
                get selection
                get insertion location
                reveal POSIX file "/tmp"
                set target of front explorer window to POSIX file "/Users"
                make new Finder window to POSIX file "/Applications"
                get current view of front window
                get selection as alias list
            end tell
            """
            let script = try #require(NSAppleScript(source: source))
            var error: NSDictionary?
            let compiled = script.compileAndReturnError(&error)
            #expect(compiled, "compiles: \(String(describing: error))")
        }

        @Test func theTargetAndTheInsertionLocationAreTheFrontFolder() async throws {
            let (fixture, _, _, documents) = try await fixture()
            defer { fixture.tearDown() }
            let target = try run("tell current application to get POSIX path of («class fvtg» of «class brow» 1 as alias)")
            #expect(target.stringValue.map { path(URL(fileURLWithPath: $0)) } == path(documents))
            #expect(urls(try run("tell current application to get «class pins» of it")).map(path) == [path(documents)])
            #expect(urls(try run("tell current application to get «class home» of it")).map(path) == [path(fixture.home)])
            #expect(urls(try run("tell current application to get «class sdsk» of it")).map(path) == ["/"])
            let name = try run("tell current application to get name of «class brow» 1")
            #expect(name.stringValue == "Documents" || name.stringValue?.isEmpty == false)
        }

        @Test func selectionCanBeReadAndSet() async throws {
            let (fixture, _, tab, documents) = try await fixture()
            defer { fixture.tearDown() }
            let report = documents.appending(component: "report.txt")
            try await fixture.select([report], in: tab)
            #expect(urls(try run("tell current application to get «class sele» of it")).map(path) == [path(report)])
            let notes = documents.appending(component: "notes.txt")
            try run("tell current application to set «class sele» of it to {POSIX file \"\(path(notes))\"}")
            try await eventuallyOnMain(timeout: .seconds(5), "the selection follows") { tab.selection.selectedItems.map(\.name) == ["notes.txt"] }
            // `as alias list`, or per item as the documented fallback.
            let list = try #require(NSAppleScript(source: "tell current application to get «class sele» of it as «class alst»"))
            var error: NSDictionary?
            let aliases = list.executeAndReturnError(&error)
            if error == nil {
                #expect(urls(aliases).map(path) == [path(notes)], "selection as alias list")
            } else {
                let fallback = try run("""
                set result to {}
                tell current application to set theItems to «class sele» of it
                repeat with anItem in theItems
                    set end of result to (anItem as alias)
                end repeat
                return result
                """)
                #expect(urls(fallback).map(path) == [path(notes)], "the per-item fallback")
            }
        }

        @Test func revealTargetMakeAndViewWork() async throws {
            let (fixture, window, _, _) = try await fixture()
            defer { fixture.tearDown() }
            let downloads = fixture.home.appending(component: "Downloads", directoryHint: .isDirectory)
            let file = try fixture.file("Downloads/setup.dmg")
            try run("tell current application to «event miscmvis» (POSIX file \"\(path(file))\")")
            try await eventuallyOnMain(timeout: .seconds(5), "the item is revealed") {
                fixture.app.windows.flatMap(\.tabs).contains { $0.location.folderURL.map(path) == path(downloads) && $0.selection.selectedItems.map(\.name) == ["setup.dmg"] }
            }
            // `set target of front window` navigates the front window's tab.
            let music = fixture.home.appending(component: "Music", directoryHint: .isDirectory)
            let front = try #require(fixture.environment.windowFactory.assembly(for: window.id)?.window)
            front.makeKeyAndOrderFront(nil)
            let frontModel = try #require((NSApp.delegate as? AppDelegate)?.explorerWindows.first?.windowModel)
            try run("tell current application to set «class fvtg» of «class brow» 1 to POSIX file \"\(path(music))\"")
            try await eventuallyOnMain(timeout: .seconds(5), "the front window navigates") { frontModel.activeTab?.location.folderURL.map(path) == path(music) }
            // `make new Finder window to …` opens a window there.
            let before = Set(fixture.app.windows.map(\.id))
            let pictures = fixture.home.appending(component: "Pictures", directoryHint: .isDirectory)
            try run("tell current application to «event corecrel» given «class kocl»:«class brow», «class to  »:(POSIX file \"\(path(pictures))\")")
            // The new window is identified by its identity, not by its position in the window list.
            try await eventuallyOnMain(timeout: .seconds(5), "a new window opens on Pictures") {
                fixture.app.windows.contains { !before.contains($0.id) && $0.activeTab?.location.folderURL.map(path) == path(pictures) }
            }
            #expect(fixture.app.windows.count == before.count + 1, "exactly one window opened")
            // `current view` reads and sets the layout.
            let shown = try #require(window.activeTab)
            shown.updateView { $0.layout = .details }
            let view = try run("tell current application to get «class pvew» of «class brow» id \"\(window.id.uuidString)\"")
            #expect(view.enumCodeValue == ScriptViewCode.listView, "Details is Finder's list view")
            try run("tell current application to set «class pvew» of «class brow» id \"\(window.id.uuidString)\" to «constant ****icnv»")
            try await eventuallyOnMain(timeout: .seconds(5), "icon view") { window.activeTab?.viewSettings.layout == .mediumIcons }
        }

        @Test func withoutAWindowTheInsertionLocationIsTheDesktop() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.adoptInDelegate()
            #expect(fixture.app.windows.isEmpty)
            let desktop = fixture.home.appending(component: "Desktop", directoryHint: .isDirectory)
            #expect(urls(try run("tell current application to get «class pins» of it")).map(path) == [path(desktop)])
            #expect(urls(try run("tell current application to get «class desk» of it")).map(path) == [path(desktop)])
            #expect(urls(try run("tell current application to get «class sele» of it")).isEmpty)
        }

        @Test func theViewCodesMapTheEightLayouts() {
            let codes = ViewLayout.allCases.map(ScriptViewCode.code(for:))
            #expect(Set(codes).count == ViewLayout.allCases.count, "one code per layout")
            for layout in ViewLayout.allCases { #expect(ScriptViewCode.layout(for: ScriptViewCode.code(for: layout)) == layout) }
            #expect(ScriptViewCode.layout(for: ScriptViewCode.columnView) == .details)
            #expect(ScriptViewCode.layout(for: ScriptViewCode.fourCharCode("zzzz")) == nil)
        }
    }
}
