import CoreGraphics
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerCommands

/// Window commands (TAB-045 … TAB-055, TABS-G9).
@MainActor
@Suite(.timeLimit(.minutes(10)), .limitedConcurrency) struct WindowCommandsTests {
    @Test func windowActionsGoThroughTheApplicationActions() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        for command in [CommandID.windowMinimize, .windowZoom, .windowFullScreen, .windowMoveToMainDisplay, .windowMinimizeAll,
                        .windowGatherWindows, .windowBringAllToFront] {
            #expect(fixture.state(command).isEnabled, "\(command)")
            #expect(await fixture.perform(command) == .performed)
        }
        #expect(fixture.actions.calls == [
            "minimize:\(window.id)", "zoom:\(window.id)", "fullScreen:\(window.id)", "moveToMainDisplay:\(window.id)", "minimizeAll",
            "gatherWindows", "bringAllToFront",
        ])
    }

    @Test func fullScreenTitleFollowsTheWindow() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.windowFullScreen, in: fixture.context()) == "Enter Full Screen") }
        fixture.actions.fullScreenWindows = [window.id]
        LocalizationOverride.withLanguage("en") { #expect(fixture.title(.windowFullScreen, in: fixture.context()) == "Exit Full Screen") }
        #expect(fixture.state(.windowFullScreen).isChecked)
    }

    @Test func windowListBringsTheChosenWindowToTheFront() async throws {
        let fixture = try await CommandFixture.make()
        let first = try await fixture.openWindow(at: "Documents")
        let second = try await fixture.openWindow(at: "Downloads")
        #expect(fixture.state(.windowWindowList, payload: .string(second.id.uuidString)).isChecked)
        #expect(!fixture.state(.windowWindowList, payload: .string(first.id.uuidString)).isChecked)
        await fixture.perform(.windowWindowList, payload: .string(first.id.uuidString))
        #expect(fixture.actions.calls.last == "bringToFront:\(first.id)")
        #expect(!fixture.state(.windowWindowList, payload: .string(UUID().uuidString)).isEnabled)
    }

    // MARK: TAB-045, TAB-046

    @Test func closeWindowAsksOnlyWithTheSettingAndSeveralTabs() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        window.openTab(at: fixture.location("Downloads"))
        try await fixture.set(true, for: AppSettings.Keys.generalTabsConfirmClosingMultipleTabs)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "cancel") }
        #expect(await fixture.perform(.windowCloseWindow) == .cancelled)
        guard case .showAlert(let request)? = fixture.dialogs.calls.last else {
            Issue.record("expected the confirmation")
            return
        }
        LocalizationOverride.withLanguage("en") { #expect(CommandTexts.closeWindowQuestion(2) == "Close this window with 2 tabs?") }
        #expect(request.buttons.first?.id == "close")
        #expect(fixture.app.window(withID: window.id) != nil)
        fixture.dialogs.alertResponse = { _ in AlertResponse(buttonID: "close") }
        #expect(await fixture.perform(.windowCloseWindow) == .performed)
        #expect(fixture.app.windows.isEmpty)
        await fixture.perform(.tabReopenClosed)
        #expect(fixture.app.windows.first?.tabs.count == 2, "⇧⌘T restores all tabs")
    }

    @Test func closeWindowWithoutTheSettingDoesNotAsk() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        window.openTab(at: fixture.location("Downloads"))
        await fixture.perform(.windowCloseWindow)
        #expect(fixture.dialogs.calls.isEmpty)
        #expect(fixture.app.windows.isEmpty)
    }

    @Test func closeAllClosesEveryWindowAndReopensTheFrontmostFirst() async throws {
        let fixture = try await CommandFixture.make()
        try await fixture.openWindow(at: "Documents")
        try await fixture.openWindow(at: "Downloads")
        try await fixture.openWindow(at: "Desktop")
        let frontmost = fixture.app.windows.first?.activeTab?.location
        await fixture.perform(.windowCloseAll)
        #expect(fixture.app.windows.isEmpty)
        #expect(fixture.app.closedItems.nextIsWindow)
        await fixture.perform(.tabReopenClosed, surface: .dockMenu)
        #expect(fixture.app.windows.first?.activeTab?.location == frontmost)
    }

    // MARK: D-20, CMD-336

    @Test func focusCyclingAndTheContextMenuKey() async throws {
        let fixture = try await CommandFixture.make()
        let window = try await fixture.openWindow(at: "Documents")
        let chrome = fixture.chrome(window)
        await fixture.perform(.windowFocusNextArea, surface: .keyboard)
        await fixture.perform(.windowFocusPreviousArea, surface: .keyboard)
        #expect(chrome.calls == ["moveFocus", "moveFocus"])
        chrome.focus(.content)
        await fixture.perform(.windowShowContextMenu, surface: .keyboard)
        #expect(fixture.browser(window.activeTab)?.calls.contains("showContextMenu") == true)
        chrome.focus(.tabStrip)
        await fixture.perform(.windowShowContextMenu, surface: .keyboard)
        #expect(chrome.calls.last == "showContextMenuForFocusedElement", "the chrome opens the active tab's menu")
    }

    @Test func fileOperationsShowsAndHidesItsWindowWithACheckMark() async throws {
        let fixture = try await CommandFixture.make()
        #expect(!fixture.state(.windowFileOperations).isChecked)
        await fixture.perform(.windowFileOperations)
        #expect(fixture.dialogs.callNames == ["showFileOperations"])
        #expect(fixture.state(.windowFileOperations).isChecked, "OPS-041: checked while the window is shown")
        await fixture.perform(.windowFileOperations)
        #expect(fixture.dialogs.callNames == ["showFileOperations", "hideFileOperations"])
        #expect(!fixture.state(.windowFileOperations).isChecked)
    }

    // MARK: TABS-G9

    @Test func fittedFramesStayOnTheDisplayAndCascade() {
        let visible = CGRect(x: 0, y: 0, width: 1000, height: 800)
        let offscreen = CGRect(x: 2500, y: -300, width: 600, height: 400)
        let fitted = AppKitApplicationActions.fittedFrame(offscreen, in: visible, avoiding: [])
        #expect(visible.contains(fitted))
        #expect(fitted.size == offscreen.size)
        let huge = AppKitApplicationActions.fittedFrame(CGRect(x: 0, y: 0, width: 3000, height: 3000), in: visible, avoiding: [])
        #expect(huge == visible)
        let cascaded = AppKitApplicationActions.fittedFrame(fitted, in: visible, avoiding: [fitted])
        #expect(cascaded.minX == fitted.minX + 20 || cascaded.minX == visible.minX)
        #expect(cascaded != fitted)
        #expect(visible.contains(cascaded))
    }

    @Test func theWindowIdentifierConvention() {
        let id = UUID()
        #expect(AppKitApplicationActions.windowIdentifier(for: id).rawValue == "de.macexplorer.browserWindow." + id.uuidString)
    }
}
