import AppKit
import ExplorerCore
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The first-run assistant (DEV-199): once, at the first normal launch, with the steps that
    /// are not completed; completed steps never come back.
    @Suite(.timeLimit(.minutes(2))) struct FirstRunE2ETests {
        func onboardingRequests(_ fixture: AppTestFixture) -> [OnboardingRequest] {
            fixture.dialogs.calls.compactMap { if case .showOnboarding(let request) = $0 { request } else { nil } }
        }

        @Test func thePendingStepsLeaveOutCompletedOnes() {
            #expect(FirstRunAssistant.pendingSteps(completed: []) == OnboardingStep.allCases)
            #expect(FirstRunAssistant.pendingSteps(completed: ["fullDiskAccess", "welcome"]) == [.finderSidebarImport, .defaultFileViewer, .launchAtLogin, .globalShortcut])
            #expect(FirstRunAssistant.pendingSteps(completed: OnboardingStep.allCases.filter { $0 != .welcome }.map(\.rawValue)).isEmpty,
                    "the welcome page alone is not shown")
        }

        @Test func theAssistantOpensOnceAndRemembersCompletedSteps() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            _ = try await fixture.openWindow(at: fixture.home)
            #expect(!FirstRunAssistant.shouldRun(settings: fixture.app.settings, launch: .login), "a login launch never opens it")
            fixture.dialogs.onboardingResult = OnboardingResult(completedSteps: [.welcome, .fullDiskAccess])
            let result = await FirstRunAssistant.runIfNeeded(in: fixture.app, launch: .normal)
            #expect(result != nil)
            #expect(onboardingRequests(fixture).map(\.steps) == [OnboardingStep.allCases])
            try await eventuallyOnMain(timeout: .seconds(5), "the completed steps are stored") {
                Set(fixture.app.settings[AppSettings.Keys.uiOnboardingCompletedSteps]) == ["welcome", "fullDiskAccess"]
            }
            try await eventuallyOnMain(timeout: .seconds(5), "the assistant is marked as shown") {
                fixture.app.settings[AppSettings.Keys.uiDismissedTips].contains(FirstRunAssistant.shownTipID)
            }
            // The next launch does not open it again.
            #expect(await FirstRunAssistant.runIfNeeded(in: fixture.app, launch: .normal) == nil)
            #expect(onboardingRequests(fixture).count == 1)
        }

        @Test func completedStepsAreLeftOut() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.uiOnboardingCompletedSteps, ["welcome", "fullDiskAccess", "defaultFileViewer"])
            fixture.dialogs.onboardingResult = OnboardingResult(completedSteps: [.launchAtLogin])
            _ = await FirstRunAssistant.runIfNeeded(in: fixture.app, launch: .normal)
            #expect(onboardingRequests(fixture).first?.steps == [.finderSidebarImport, .launchAtLogin, .globalShortcut],
                    "the Full Disk Access step is not shown again after completion")
            try await eventuallyOnMain(timeout: .seconds(5), "the new step is added") {
                fixture.app.settings[AppSettings.Keys.uiOnboardingCompletedSteps].contains("launchAtLogin")
            }
            #expect(fixture.app.settings[AppSettings.Keys.uiOnboardingCompletedSteps].contains("fullDiskAccess"), "earlier steps stay completed")
        }

        @Test func everythingCompletedOpensNothing() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try await fixture.set(AppSettings.Keys.uiOnboardingCompletedSteps, OnboardingStep.allCases.map(\.rawValue))
            #expect(await FirstRunAssistant.runIfNeeded(in: fixture.app, launch: .normal) == nil)
            #expect(onboardingRequests(fixture).isEmpty)
        }
    }
}
