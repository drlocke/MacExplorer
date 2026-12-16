import AppKit
import Darwin
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Dialog theming (OPS-052): semantic colours only, and with Increase Contrast and Reduce
/// Transparency every text of the File Operations window and of the conflict, error and delete
/// sheets reaches 4.5 : 1 in light and dark appearance.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogThemingTests {
    static let highContrast = AccessibilityEnvironment.Snapshot(reduceTransparency: true, increaseContrast: true)

    @Test func strengthenedColoursKeepTheirHueAndReachTheMinimum() throws {
        for color in [NSColor.secondaryLabelColor, .tertiaryLabelColor, .systemRed, .systemOrange, .systemBlue, .linkColor] {
            let strong = DialogContrast.strengthened(color, minimum: 4.5, background: .windowBackgroundColor)
            for appearance in DialogContrast.appearances {
                let ratio = try #require(DialogContrast.ratio(of: strong, on: .windowBackgroundColor, in: appearance))
                #expect(ratio >= 4.5, "\(color) in \(appearance.name.rawValue): \(ratio)")
            }
        }
        let red = DialogContrast.strengthened(.systemRed, minimum: 4.5, background: .windowBackgroundColor)
        let light = try #require(NSAppearance(named: .aqua))
        let rgb = try #require(ContrastMath.RGBA(red, in: light))
        #expect(rgb.red > rgb.green && rgb.red > rgb.blue, "an error text stays red")
    }

    @Test func theFileOperationsWindowMeetsTheContrastMinimum() async throws {
        let fixture = try await CoordinatorFixture.make(accessibility: Self.highContrast)
        let window = fixture.coordinator.fileOperations.operationsWindow
        let running = try await fixture.base.submit(progress(items: 12, bytes: 8_000, doneBytes: 3_000, phase: .running, current: "IMG_4711.jpg",
                                                             speed: 42_000))
        _ = try await fixture.base.submit(progress(.move, source: "Downloads", destination: "Archive", items: 3, phase: .paused))
        window.model.showError(FileOperationRow.PendingError(text: "Destination Folder Access Denied",
                                                             buttons: [.init(id: "skip", title: "Skip")]), for: running) { _ in }
        window.model.showsMoreDetails = true
        window.update()
        try await eventuallyOnMain { window.rowViews.count == 2 }
        window.update()
        let content = try #require(window.panel.contentView)
        #expect(DialogContrast.lowContrastTexts(in: content).isEmpty, "\(DialogContrast.lowContrastTexts(in: content))")
    }

    @Test func withoutIncreaseContrastTheAuditFindsTheSecondaryTexts() async throws {
        let fixture = try await CoordinatorFixture.make()
        let window = fixture.coordinator.fileOperations.operationsWindow
        _ = try await fixture.base.submit(progress(items: 12, bytes: 8_000, doneBytes: 3_000, phase: .running))
        window.update()
        try await eventuallyOnMain { window.rowViews.count == 1 }
        let content = try #require(window.panel.contentView)
        #expect(!DialogContrast.lowContrastTexts(in: content).isEmpty, "the audit is not vacuous: system secondary text is below 4.5 : 1 in light mode")
    }

    @Test func theConflictErrorAndDeleteSheetsMeetTheContrastMinimum() async throws {
        let fixture = try await CoordinatorFixture.make(accessibility: Self.highContrast)
        let coordinator = fixture.coordinator
        let anchor = fixture.anchor
        // Replace or Skip Files.
        let job = progress(items: 2)
        let conflictTask = Task { await coordinator.resolveConflicts([conflict("Quarterly report.docx", sourceSize: 14_336)], job: job, anchor: anchor) }
        let conflictSheet = try await fixture.base.waitForPresentation()
        let conflictContent = try #require(conflictSheet.window.contentView)
        #expect(DialogContrast.lowContrastTexts(in: conflictContent).isEmpty, "\(DialogContrast.lowContrastTexts(in: conflictContent))")
        conflictTask.cancel()
        _ = await conflictTask.value
        // The error sheet.
        let item = URL(filePath: "/Users/alex/Documents/report.docx")
        let failure = OperationFailure(error: ExplorerError(.readFailed, url: item, domain: NSPOSIXErrorDomain, code: Int(EIO), posixCode: EIO), item: item,
                                       context: FailureContext(phase: .sourceDataRead, role: .source, volumeName: "IMG", attempts: 1, failureOffset: 4_096))
        let errorTask = Task { await coordinator.recover(from: failure, job: progress(items: 5, done: 1), anchor: anchor) }
        try await eventuallyOnMain { fixture.base.host.visible.count == 1 }
        let errorContent = try #require(fixture.base.host.visible.last?.window.contentView)
        #expect(DialogContrast.lowContrastTexts(in: errorContent).isEmpty, "\(DialogContrast.lowContrastTexts(in: errorContent))")
        errorTask.cancel()
        _ = await errorTask.value
        // The delete confirmation: a system alert with MacExplorer's item summary.
        let file = try fixture.base.temp.createFile("Users/alex/Notes.txt", contents: "notes")
        let deleteTask = Task {
            await coordinator.confirmDelete(DeleteConfirmation(kind: .deletePermanently, names: ["Notes.txt"]), items: [file], anchor: anchor)
        }
        try await eventuallyOnMain { fixture.base.host.visible.count == 1 }
        let alert = try #require(coordinator.confirmations.currentAlert)
        let accessory = try #require(alert.alert.accessoryView)
        #expect(DialogContrast.lowContrastTexts(in: accessory).isEmpty, "\(DialogContrast.lowContrastTexts(in: accessory))")
        deleteTask.cancel()
        _ = await deleteTask.value
    }

    @Test func dialogSourcesUseSemanticColoursOnly() throws {
        let sources = LocalizationTests.packageRoot.appendingPathComponent("Sources/ExplorerDialogsUI")
        let pattern = try NSRegularExpression(pattern: #"NSColor\((red|srgbRed|calibratedRed|deviceRed|white|calibratedWhite|deviceWhite|displayP3Red|hue|calibratedHue)\b|Color\((red|white|hue):|#colorLiteral|CGColor\((red|gray|srgbRed)\b|NSColor\.(black|white|red|green|blue|yellow|orange|gray|darkGray|lightGray|brown|purple|cyan|magenta)\b"#)
        var findings: [String] = []
        let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated() where !line.contains("color:allow") {
                if pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                    findings.append("\(url.lastPathComponent):\(number + 1)")
                }
            }
        }
        #expect(findings.isEmpty, "hard-coded colours: \(findings)")
    }

    /// A11Y-G083: dialog text never uses a literal point size; sizes come from the system
    /// (NSFont.systemFontSize, text styles) or ExplorerDesign's Typography tokens, so they follow
    /// the app text size.
    @Test func dialogSourcesUseNoLiteralFontSizes() throws {
        let sources = LocalizationTests.packageRoot.appendingPathComponent("Sources/ExplorerDialogsUI")
        let pattern = try NSRegularExpression(pattern: #"(ofSize|\.system\(size): *[0-9]"#)
        var findings: [String] = []
        let enumerator = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: url, encoding: .utf8)
            for (number, line) in text.components(separatedBy: "\n").enumerated() where !line.contains("lint:allow") {
                if pattern.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)) != nil {
                    findings.append("\(url.lastPathComponent):\(number + 1)")
                }
            }
        }
        #expect(findings.isEmpty, "literal font sizes: \(findings)")
    }
}
