import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// Label in name (A11Y-G060, A11Y-G136; WCAG 2.5.3): in every reachable window state, in
    /// English and German, the accessibility name of every button, menu button, segment, tab,
    /// disclosure triangle and check box starts with the text it shows, or for icon-only controls
    /// with its tooltip's title, so Voice Control's "Click <visible text>" reaches it.
    @Suite(.timeLimit(.minutes(5))) struct LabelInNameE2ETests {
        @Test(arguments: ["en", "de"], AuditState.parts)
        func everyNameStartsWithItsVisibleText(language: String, part: Int) async throws {
            let found = try await AccessibilityAuditE2ETests.issues(language: language, states: AuditState.part(part)) { AccessibilityWalker.labelInNameIssues($0) }
            AccessibilityAuditE2ETests.expectNoUnknownIssues(found, kind: "label-in-name issues")
        }

        /// A11Y-G060 for the dialogs and windows of A11Y-G130 (Properties tabs, the conflict
        /// dialogs, File Operations, Choose Details, the folder picker, Settings tabs).
        @Test(arguments: ["en", "de"])
        func everyDialogNameStartsWithItsVisibleText(language: String) async throws {
            let found = try await AccessibilityAuditE2ETests.dialogIssues(language: language) { AccessibilityWalker.labelInNameIssues($0) }
            AccessibilityAuditE2ETests.expectNoUnknownIssues(found, kind: "label-in-name issues")
        }

        /// The check is not vacuous: the walk compares names for controls that show a text.
        @Test func theWalkComparesVisibleTexts() async throws {
            let audit = try await AuditFixture.make()
            defer { audit.tearDown() }
            let window = try await audit.enter(.detailsGrouped)
            let compared = AccessibilityWalker.elements(of: window).filter { element in
                guard let role = element.role, [.button, .menuButton, .checkBox, .radioButton, .popUpButton].contains(role) else { return false }
                return !element.visibleText.isEmpty || !element.toolTip.isEmpty
            }
            #expect(compared.count >= 5, "\(compared.count) controls with a visible text or tooltip")
        }

        /// A control whose name does not start with its visible text is reported; ellipses, case
        /// and no-break spaces do not count as differences.
        @Test func aMismatchIsReported() {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            // Buttons that are elements themselves, like the app's AccessibleButton (off-screen
            // buttons report no role on macOS 26, so the role is set).
            func button(_ title: String, label: String) -> NSButton {
                let button = NSButton(title: title, target: nil, action: nil)
                button.setAccessibilityElement(true)
                button.setAccessibilityRole(.button)
                button.setAccessibilityLabel(label)
                return button
            }
            let mismatch = button("Open", label: "Delete")
            let match = button("New Folder…", label: "new\u{00A0}folder")
            match.frame.origin.x = 120
            window.contentView?.addSubview(mismatch)
            window.contentView?.addSubview(match)
            let issues = AccessibilityWalker.labelInNameIssues(window)
            let walked = AccessibilityWalker.elements(of: window).map { "\($0.path) \($0.name) [\($0.visibleText)]" }
            #expect(issues.count == 1 && issues.first?.contains("Delete") == true, "\(issues); walked \(walked)")
        }
    }
}
