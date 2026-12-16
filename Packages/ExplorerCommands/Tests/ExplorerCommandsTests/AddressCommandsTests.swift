import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Address bar commands and typed addresses (NAV-018, NAV-035, NAV-046 … NAV-052, NAV-064, NAV-G003).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct AddressCommandsTests {
    private func setup() async throws -> (CommandFixture, WindowModel, TabModel) {
        let fixture = try await CommandFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        fixture.folder("Documents/Q1:Q2 Folder")
        let window = try await fixture.openWindow(at: "Documents")
        return (fixture, window, try #require(window.activeTab))
    }

    private func pasteboard(_ fixture: CommandFixture) -> NSPasteboard { fixture.testPasteboard.pasteboard }

    // MARK: NAV-015, NAV-060

    @Test func editAddressAndShowHistoryFocusTheAddressBar() async throws {
        let (fixture, window, _) = try await setup()
        await fixture.perform(.addressEdit, surface: .keyboard)
        await fixture.perform(.addressShowHistory, surface: .keyboard)
        #expect(fixture.chrome(window).calls == ["focusAddressBar", "showAddressHistory"], "F4 opens the history drop-down (NAV-063)")
        #expect(fixture.chrome(window).addressBarRequests.first?.editing == true)
    }

    // MARK: NAV-018, NAV-G003

    @Test func copyAddressWritesTheFolderAndItsPath() async throws {
        let (fixture, _, tab) = try await setup()
        await tab.navigate(to: fixture.location("Documents/Q1:Q2 Folder"))
        #expect(await fixture.perform(.addressCopyAddress) == .performed)
        let urls = pasteboard(fixture).readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        #expect(urls.map(\.lastPathComponent) == ["Q1:Q2 Folder"])
        #expect(pasteboard(fixture).string(forType: .string) == fixture.home + "/Documents/Q1:Q2 Folder", "the POSIX form with the colon")
        #expect(fixture.app.clipboard.canPaste, "pasting it copies the folder")
    }

    @Test func copyAddressAsTextWritesOnlyText() async throws {
        let (fixture, _, _) = try await setup()
        await fixture.perform(.addressCopyAddressAsText)
        #expect(pasteboard(fixture).string(forType: .string) == fixture.app.editText(for: fixture.location("Documents")))
        #expect(!(pasteboard(fixture).types ?? []).contains(.fileURL))
        let trash = try await fixture.openWindow(at: .trash)
        await fixture.app.dispatcher.perform(.addressCopyAddressAsText, in: fixture.context(trash))
        #expect(pasteboard(fixture).string(forType: .string) == fixture.app.editText(for: .trash))
    }

    @Test func copyAddressIsDisabledOnHome() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: .home)
        #expect(!fixture.state(.addressCopyAddress).isEnabled)
        #expect(!fixture.state(.addressCopyAddressAsText).isEnabled)
    }

    @Test func copyAddressOfAClickedTab() async throws {
        let (fixture, window, _) = try await setup()
        let other = window.openTab(at: fixture.location("Downloads"), activate: false)
        let menu = fixture.app.dispatcher.contextMenuContext(tab: window.activeTab, window: window, targetKind: .tab, clickedTabID: other.id)
        await fixture.app.dispatcher.perform(.addressCopyAddress, in: menu)
        #expect(pasteboard(fixture).string(forType: .string) == fixture.home + "/Downloads")
    }

    // MARK: NAV-035

    @Test func pasteAndGoNavigatesToThePastedPath() async throws {
        let (fixture, _, tab) = try await setup()
        pasteboard(fixture).clearContents()
        pasteboard(fixture).setString(fixture.home + "/Downloads", forType: .string)
        #expect(fixture.state(.addressPasteAndGo).isEnabled)
        #expect(await fixture.perform(.addressPasteAndGo) == .performed)
        #expect(tab.location.folderURL?.lastPathComponent == "Downloads")
        #expect(fixture.app.stores.addressHistory.entries.first?.text == fixture.home + "/Downloads")
        pasteboard(fixture).clearContents()
        pasteboard(fixture).setData(Data([0x89, 0x50]), forType: .png)
        #expect(!fixture.state(.addressPasteAndGo).isEnabled, "an image is not an address")
    }

    // MARK: NAV-064

    @Test func deleteAddressBarHistoryEmptiesIt() async throws {
        let (fixture, _, _) = try await setup()
        #expect(!fixture.state(.addressClearHistory).isEnabled)
        _ = fixture.app.stores.addressHistory.record("~/Downloads", resolvedTarget: fixture.home + "/Downloads")
        #expect(fixture.state(.addressClearHistory).isEnabled)
        await fixture.perform(.addressClearHistory)
        #expect(fixture.app.stores.addressHistory.entries.isEmpty)
    }

    // MARK: NAV-046 … NAV-052

    @Test func typingAFilePathOpensTheFileAndRecordsIt() async throws {
        let (fixture, _, tab) = try await setup()
        let path = fixture.home + "/Documents/notes.txt"
        #expect(await fixture.perform(.goGoToFolder, payload: .string(path)) == .performed)
        #expect(fixture.fakes.applications.opened == [URL(filePath: path)])
        #expect(tab.location.folderURL?.lastPathComponent == "Documents", "the tab stays")
        #expect(fixture.app.stores.addressHistory.entries.first?.text == path)
    }

    @Test func commandReturnOpensTheTypedFolderInANewTab() async throws {
        let (fixture, window, tab) = try await setup()
        await fixture.perform(.goGoToFolder, modifiers: [.command], payload: .string(fixture.home + "/Downloads"))
        #expect(tab.location.folderURL?.lastPathComponent == "Documents")
        #expect(window.tabs.count == 2)
        #expect(window.activeTab?.location.folderURL?.lastPathComponent == "Downloads")
    }

    @Test func resolutionsTheModelLeavesToTheCommandsRun() async throws {
        let (fixture, _, tab) = try await setup()
        let context = fixture.context()
        let folder = fixture.folderURL("Documents")
        let terminal = fixture.app.settings[AppSettings.Keys.integrationsTerminalApp]
        _ = await AddressCommands.perform(.openTerminal(folder: folder), text: "zsh", tab: tab, context: context, environment: fixture.environment)
        #expect(fixture.terminal.windows.map(\.folder) == [folder])
        #expect(fixture.terminal.windows.first?.terminal == terminal)
        _ = await AddressCommands.perform(.runInTerminal(command: "ls -la", folder: folder), text: "ls -la", tab: tab, context: context,
                                          environment: fixture.environment)
        #expect(fixture.terminal.commands.first?.command == "ls -la")
        let app = URL(filePath: "/System/Applications/TextEdit.app", directoryHint: .isDirectory)
        _ = await AddressCommands.perform(.launchApp(app, arguments: ["notes.txt"]), text: "notepad notes.txt", tab: tab, context: context,
                                          environment: fixture.environment)
        #expect(fixture.launcher.launches.first?.arguments == ["notes.txt"])
        let web = try #require(URL(string: "https://example.com"))
        _ = await AddressCommands.perform(.openURL(web), text: "https://example.com", tab: tab, context: context, environment: fixture.environment)
        #expect(fixture.fakes.applications.openedAddresses == [web])
        #expect(tab.location.folderURL?.lastPathComponent == "Documents", "URLs never navigate the tab")
        _ = await AddressCommands.perform(.openAirDrop, text: "AirDrop", tab: tab, context: context, environment: fixture.environment)
        #expect(fixture.fakes.applications.opened.last == GoCommands.airDropApplication)
        #expect(fixture.app.stores.addressHistory.entries.map(\.text).contains("https://example.com"))
    }

    @Test func ftpAddressesOpenInTheirAppWithANoteThatNamesIt() async throws {
        // NAV-048: "MacExplorer can’t browse FTP servers. The address was opened in “Transmit”."
        let (fixture, window, tab) = try await setup()
        let ftp = try #require(URL(string: "ftp://files.example.com/pub"))
        fixture.fakes.applications.schemeHandlers = ["ftp": ApplicationInfo(url: URL(filePath: "/Applications/Transmit.app", directoryHint: .isDirectory),
                                                                            bundleIdentifier: "com.panic.transmit", name: "Transmit")]
        _ = await AddressCommands.perform(.openURL(ftp), text: "ftp://files.example.com/pub", tab: tab, context: fixture.context(),
                                          environment: fixture.environment)
        #expect(fixture.fakes.applications.openedAddresses == [ftp])
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.ftpNote(openedIn: "Transmit"))
        #expect(LocalizationOverride.withLanguage("en") { CommandTexts.ftpNote(openedIn: "Transmit") }
            == "MacExplorer can’t browse FTP servers. The address was opened in “Transmit”.")
        #expect(LocalizationOverride.withLanguage("de") { CommandTexts.ftpNote(openedIn: "Transmit") }
            == "MacExplorer kann keine FTP-Server durchsuchen. Die Adresse wurde in „Transmit“ geöffnet.")
        fixture.fakes.applications.schemeHandlers = [:]
        _ = await AddressCommands.perform(.openURL(ftp), text: "ftp://files.example.com/pub", tab: tab, context: fixture.context(),
                                          environment: fixture.environment)
        #expect(fixture.app.feedback.message(for: window.id)?.text == CommandTexts.ftpNote, "without a known handler the general note")
    }

    @Test func sharesAreMountedThenNavigated() async throws {
        let (fixture, _, tab) = try await setup()
        let share = try #require(URL(string: "smb://server/share"))
        let mountPoint = URL(filePath: fixture.home + "/Downloads", directoryHint: .isDirectory)
        fixture.fakes.mounter.setMountPoint(mountPoint, for: share)
        fixture.folder("Downloads/sub")
        _ = await AddressCommands.perform(.mount(share, innerPath: "sub"), text: "smb://server/share/sub", tab: tab, context: fixture.context(),
                                          environment: fixture.environment)
        #expect(fixture.fakes.mounter.mounted == [share])
        #expect(tab.location.folderURL?.commandPath == fixture.folderURL("Downloads/sub").commandPath)
    }

    /// NAV-049: while a typed share mounts, "Connecting to “server”…" is shown with Cancel; the
    /// sheet closes when the mount ends and the tab shows the share's folder.
    @Test func mountingShowsTheConnectionSheet() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.panels.showsProgressSheets = true
        let share = try #require(URL(string: "smb://server/share"))
        fixture.fakes.mounter.setMountPoint(URL(filePath: fixture.home + "/Downloads", directoryHint: .isDirectory), for: share)
        #expect(await AddressCommands.perform(.mount(share, innerPath: ""), text: "\\\\server\\share", tab: tab, context: fixture.context(),
                                              environment: fixture.environment) == .performed)
        let shown = try #require(fixture.panels.progressSheets.first)
        #expect(shown.request.message == NetworkMounter.connectingText(server: "server"))
        #expect(shown.sheet.isClosed)
        #expect(tab.location.folderURL?.commandPath == fixture.folderURL("Downloads").commandPath)
        LocalizationOverride.withLanguage("en") { #expect(NetworkMounter.connectingText(server: "server") == "Connecting to “server”…") }
        LocalizationOverride.withLanguage("de") {
            #expect(NetworkMounter.connectingText(server: "server").replacingOccurrences(of: "\u{00A0}", with: " ") == "Verbindung zu „server“ wird hergestellt …")
        }
    }

    /// NAV-049: Cancel in the connection sheet cancels the mount; nothing else happens.
    @Test func cancelInTheConnectionSheetCancelsTheMount() async throws {
        let (fixture, _, _) = try await setup()
        fixture.panels.showsProgressSheets = true
        let mounter = HangingMounter()
        let share = try #require(URL(string: "smb://server/share"))
        let environment = fixture.environment
        let context = fixture.context()
        let mount = Task { @MainActor in
            do {
                _ = try await ConnectionProgress.mount(share, mounter: mounter, environment: environment, anchor: context.dialogAnchor)
                return ExplorerError.Kind.underlying
            } catch {
                return error.asExplorerError.kind
            }
        }
        try await eventuallyOnMain("the sheet is shown") { !fixture.panels.progressSheets.isEmpty && mounter.state.current.started }
        let shown = try #require(fixture.panels.progressSheets.first)
        #expect(!shown.sheet.isClosed)
        shown.cancel()
        #expect(await mount.value == .cancelled)
        #expect(mounter.state.current.cancelled, "the NetFS request is cancelled")
        #expect(shown.sheet.isClosed)
    }

    /// NAV-049: an unreachable server shows "MacExplorer can’t find “\\server”."; the tab stays.
    @Test func anUnreachableServerShowsTheCantFindSheet() async throws {
        let (fixture, _, tab) = try await setup()
        let before = tab.location
        let share = try #require(URL(string: "smb://server/share"))
        fixture.fakes.mounter.setFailure(ExplorerError(.network(.unreachable), url: share))
        #expect(await AddressCommands.perform(.mount(share, innerPath: ""), text: "\\\\server\\share", tab: tab, context: fixture.context(),
                                              environment: fixture.environment) == .unavailable)
        guard case .showCantFind(let notFound)? = fixture.dialogs.calls.last else {
            Issue.record("expected the can't-find sheet")
            return
        }
        #expect(notFound.input == "\\\\server\\share")
        #expect(tab.location == before)
        #expect(AddressCommands.typedServer("", url: share) == "\\\\server", "the chrome's resolutions name the server")
        LocalizationOverride.withLanguage("en") { #expect(CommandTexts.cantFind("\\\\server") == "MacExplorer can’t find “\\\\server”.") }
    }

    @Test func aCancelledMountShowsNothing() async throws {
        let (fixture, _, tab) = try await setup()
        let share = try #require(URL(string: "smb://server/share"))
        fixture.fakes.mounter.setFailure(ExplorerError(.network(.userCancelled), url: share))
        #expect(await AddressCommands.perform(.mount(share, innerPath: ""), text: "smb://server/share", tab: tab, context: fixture.context(),
                                              environment: fixture.environment) == .cancelled)
        #expect(fixture.dialogs.calls.isEmpty)
    }

    @Test func anUnhandledSchemeAndAMissingPathShowTheCantFindSheet() async throws {
        let (fixture, _, tab) = try await setup()
        fixture.fakes.applications.handlesAddresses = false
        let url = try #require(URL(string: "x-unknown:foo"))
        #expect(await AddressCommands.perform(.openURL(url), text: "x-unknown:foo", tab: tab, context: fixture.context(),
                                              environment: fixture.environment) == .unavailable)
        guard case .showCantFind(let notFound)? = fixture.dialogs.calls.last else {
            Issue.record("expected the can't-find sheet")
            return
        }
        #expect(notFound.input == "x-unknown:foo")

        let suggestion = AddressResolution.NotFound.Suggestion(displayName: "Downloads", target: fixture.location("Downloads"), url: fixture.folderURL("Downloads"))
        fixture.dialogs.cantFindGoesToSuggestion = true
        let result = await AddressCommands.showNotFound(AddressResolution.NotFound(input: "Downloda", suggestion: suggestion), tab: tab, context: fixture.context())
        #expect(result == .performed)
        #expect(tab.location.folderURL?.lastPathComponent == "Downloads", "Go to “Downloads”")
        fixture.dialogs.cantFindGoesToSuggestion = false
        #expect(await AddressCommands.showNotFound(AddressResolution.NotFound(input: "Downloda", suggestion: suggestion), tab: tab, context: fixture.context())
            == .unavailable, "OK keeps the tab where it is")
    }

    @Test func aTypedPathThatDoesNotExistIsNotFound() async throws {
        let (fixture, _, _) = try await setup()
        let result = await fixture.perform(.goGoToFolder, payload: .string(fixture.home + "/Nowhere/else"))
        #expect(result == .unavailable)
        #expect(fixture.dialogs.callNames.last == "showCantFind")
        #expect(fixture.app.stores.addressHistory.entries.isEmpty, "a failed commit adds no history entry (NAV-062)")
    }

    // MARK: NAV-062

    /// The typed-path history records only addresses the user typed and that led somewhere:
    /// opening items, Back, Forward, Up, the Go menu and its folder lists, the navigation pane
    /// and breadcrumb clicks add nothing, and neither does a typed address that cannot be found.
    @Test func onlyTypedAddressesThatLeadSomewhereAreRecorded() async throws {
        let fixture = try await CommandFixture.make()
        fixture.files(["notes.txt"], in: "Documents")
        fixture.folder("Documents/Sub")
        let window = try await fixture.openWindow(at: "Documents")
        let tab = try #require(window.activeTab)
        let history = fixture.app.stores.addressHistory
        #expect(history.entries.isEmpty)

        // An item opened by double-click or ↩.
        try await fixture.select(["Documents/Sub"], in: tab)
        #expect(await fixture.perform(.fileOpen) == .performed)
        try await eventuallyOnMain("Sub opens") { tab.location.folderURL?.commandPath == fixture.home + "/Documents/Sub" }
        // Up, Back and Forward.
        #expect(await fixture.perform(.goUp) == .performed)
        #expect(await fixture.perform(.goBack) == .performed)
        #expect(await fixture.perform(.goForward) == .performed)
        // The Go menu, its folder lists and a history entry.
        #expect(await fixture.perform(.goDownloads) == .performed)
        #expect(await fixture.perform(.goHome) == .performed)
        #expect(await fixture.perform(.goRecentFolders, payload: .url(fixture.folderURL("Documents"))) == .performed)
        if let entry = tab.history.back.first {
            #expect(await fixture.perform(.goHistory, payload: .historyEntry(entry.id)) == .performed)
        }
        // A navigation pane node opened from its context menu, and a breadcrumb segment click
        // (the chrome navigates the tab directly).
        let node = FileItem(url: fixture.folderURL("Desktop"), kind: .folder)
        let nodeMenu = CommandContext(app: fixture.app, window: window, surface: .contextMenu, targetKind: .navigationFolder, clickedItem: node, items: [node])
        #expect(await fixture.app.dispatcher.perform(.fileOpen, in: nodeMenu) == .performed)
        await tab.navigate(to: fixture.location("Documents"))
        try await fixture.waitUntilLoaded(tab)
        #expect(history.entries.isEmpty, "\(history.entries.map(\.text))")

        // A typed address that cannot be found (NAV-052) adds nothing either.
        #expect(await fixture.perform(.goGoToFolder, payload: .string(fixture.home + "/Documents/Missing")) == .unavailable)
        #expect(fixture.dialogs.callNames.contains("showCantFind"))
        #expect(history.entries.isEmpty)

        // A typed address that leads somewhere is recorded once.
        #expect(await fixture.perform(.goGoToFolder, payload: .string(fixture.home + "/Downloads")) == .performed)
        #expect(history.entries.map(\.text) == [fixture.home + "/Downloads"])
        #expect(await fixture.perform(.goBack) == .performed)
        #expect(history.entries.count == 1, "going back records nothing")
    }
}

/// A mounter whose mount runs until it is cancelled (at most 10 s).
nonisolated final class HangingMounter: NetworkMounting, @unchecked Sendable {
    struct State {
        var started = false
        var cancelled = false
    }

    let state = Guarded(State())

    func mount(_ url: URL) async throws -> URL {
        state.update { $0.started = true }
        return try await withTaskCancellationHandler {
            for _ in 0..<500 { try await Task.sleep(for: .milliseconds(20)) }
            throw ExplorerError(.network(.unreachable), url: url)
        } onCancel: {
            state.update { $0.cancelled = true }
        }
    }
}
