import AppKit
import ExplorerCommands
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The first-run assistant's "Bring your Finder favorites?" page (MAC-G030, SEARCH-G006) in
    /// the real onboarding window of ExplorerDialogsUI, built by the app's dialog coordinator
    /// over a recording window presenter (nothing appears on screen; login item and default-app
    /// states come from recording services). The app asks the import's own Finder sidebar reader
    /// before the window appears: when it returns nothing to import — no Full Disk Access, an
    /// unreadable list, the 2-second timeout — the page is skipped without an error and the
    /// Searching page stays.
    @Suite(.timeLimit(.minutes(2))) struct OnboardingE2ETests {
        /// Opens the onboarding with every step and waits until its window is shown.
        static func showOnboarding(_ harness: DialogHarness) async throws -> (window: OnboardingWindowController, result: Task<OnboardingResult, Never>) {
            let coordinator = try harness.coordinator
            let result = Task { await coordinator.showOnboarding(OnboardingRequest(steps: OnboardingStep.allCases)) }
            try await eventuallyOnMain(timeout: .seconds(10), "the onboarding window is shown") { coordinator.onboardingWindow?.isShown == true }
            return (try #require(coordinator.onboardingWindow), result)
        }

        /// A failing reader: the import page is left out, the Searching page stays, and the
        /// skipped step does not count as completed (a later onboarding offers it again).
        @Test func aFailingFinderSidebarReaderSkipsTheImportPage() async throws {
            let harness = try await DialogHarness.make(settingsSystem: RecordingSettingsSystemServices())
            defer { harness.tearDown() }
            let tools = ScriptedFinderSidebarTools(sidebar: nil)
            harness.fixture.environment.commandEnvironment.tools = tools
            let (window, result) = try await Self.showOnboarding(harness)
            #expect(tools.readCount >= 1, "the app asks the import's reader before the window appears")
            #expect(!window.model.pages.contains(.step(.finderSidebarImport)), "the import page is skipped: \(window.model.pages)")
            #expect(window.model.pages.contains(.searching), "the Searching page stays")
            #expect(window.model.lastError == nil, "no error is shown")
            #expect(harness.host.presentations.isEmpty, "no error dialog appears")
            window.finish()
            let answer = await result.value
            #expect(!answer.completedSteps.contains(.finderSidebarImport))
        }

        /// The production reader over a home folder without Finder's sidebar list (the fixture's
        /// home) cannot read it, so the page is skipped as well.
        @Test func theAppsOwnReaderSkipsThePageWhenFindersListIsMissing() async throws {
            let harness = try await DialogHarness.make(settingsSystem: RecordingSettingsSystemServices())
            defer { harness.tearDown() }
            #expect(harness.fixture.environment.commandEnvironment.tools is LiveToolServices, "the app's own reader is used")
            let (window, result) = try await Self.showOnboarding(harness)
            #expect(!window.model.pages.contains(.step(.finderSidebarImport)), "the import page is skipped: \(window.model.pages)")
            #expect(window.model.pages.contains(.searching))
            window.finish()
            _ = await result.value
        }

        /// A readable list keeps the page ("Bring your Finder favorites?"), followed by the
        /// Searching page.
        @Test func aReadableFinderSidebarKeepsThePage() async throws {
            let harness = try await DialogHarness.make(settingsSystem: RecordingSettingsSystemServices())
            defer { harness.tearDown() }
            let projects = try harness.fixture.folder("Documents/Projects")
            let tools = ScriptedFinderSidebarTools(sidebar: FinderSidebarImport(favorites: [FinderFavorite(name: "Projects", url: projects, isAvailable: true)]))
            harness.fixture.environment.commandEnvironment.tools = tools
            let (window, result) = try await Self.showOnboarding(harness)
            let pages = window.model.pages
            let importIndex = try #require(pages.firstIndex(of: .step(.finderSidebarImport)), "the import page is offered: \(pages)")
            #expect(pages.indices.contains(importIndex + 1) && pages[importIndex + 1] == .searching, "the Searching page follows the import: \(pages)")
            while window.model.page != .step(.finderSidebarImport), !window.model.isLastStep { window.model.skip() }
            #expect(window.model.page == .step(.finderSidebarImport))
            LocalizationOverride.withLanguage("en") { #expect(window.model.title == "Bring your Finder favorites?") }
            LocalizationOverride.withLanguage("de") { #expect(window.model.title == "Finder-Favoriten übernehmen?") }
            window.finish()
            _ = await result.value
        }
    }
}
