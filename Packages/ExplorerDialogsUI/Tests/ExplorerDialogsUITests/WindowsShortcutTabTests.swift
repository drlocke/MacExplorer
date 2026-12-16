import AppKit
@testable import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The read-only Windows Shortcut tab of `.lnk` files (PANE-154, DEV-181). A separate file:
/// building a `ShellLink` needs Core's internal initializer.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct WindowsShortcutTabTests {
    @Test func windowsShortcutsAreReadOnly() async throws {
        let fixture = try await PropertiesFixture.make()
        let url = fixture.file("Desktop/Tool.lnk")
        let link = ShellLinkParser.ShellLink(linkFlags: 0, fileAttributes: 0, fileSize: 0, localBasePath: "C:\\Tools\\tool.exe",
                                             workingDirectory: "C:\\Tools", arguments: "--fast")
        fixture.dataSource.setShellLink(link, for: url)
        let controller = try await fixture.open([url])
        let tab = try #require(controller.tab(.alias) as? AliasTab)
        #expect(tab.argumentsValue.stringValue == "--fast")
        #expect(tab.startInValue.stringValue == "C:\\Tools")
        #expect(tab.form.isShown("arguments"))
        #expect(tab.showOriginalButton.isHidden)
        #expect(tab.changeIconButton.isHidden)
    }
}
