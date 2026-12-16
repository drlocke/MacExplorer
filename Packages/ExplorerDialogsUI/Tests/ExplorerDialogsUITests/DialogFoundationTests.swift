import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// Keys, buttons, sessions, windows and placement shared by every dialog (CMD-458, §5.4).
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogFoundationTests {
    // MARK: Keys

    @Test func dialogKeysAreRecognized() {
        #expect(DialogKey(Keys.returnKey) == .defaultAction)
        #expect(DialogKey(keyEvent("\u{3}", keyCode: 76)) == .defaultAction)
        #expect(DialogKey(Keys.escape) == .cancel)
        #expect(DialogKey(Keys.commandPeriod) == .cancel)
        #expect(DialogKey(Keys.space) == .space)
        #expect(DialogKey(Keys.commandR) == .command("r"))
        #expect(DialogKey(keyEvent("R", keyCode: 15, modifiers: .command)) == .command("r"))
        #expect(DialogKey(keyEvent("r", keyCode: 15, modifiers: [.command, .option])) == nil)
        #expect(DialogKey(keyEvent("a", keyCode: 0)) == nil)
        #expect(DialogKey(keyEvent("\r", keyCode: 36, modifiers: .shift)) == nil)
    }

    @Test func keyEquivalentsApplyToButtons() {
        let button = NSButton()
        DialogKeyEquivalent.defaultAction.apply(to: button)
        #expect(button.keyEquivalent == "\r")
        DialogKeyEquivalent.cancel.apply(to: button)
        #expect(button.keyEquivalent == "\u{1b}")
        DialogKeyEquivalent.command("r").apply(to: button)
        #expect(button.keyEquivalent == "r")
        #expect(button.keyEquivalentModifierMask == .command)
        DialogKeyEquivalent.none.apply(to: button)
        #expect(button.keyEquivalent.isEmpty)
        #expect(DialogKeyEquivalent.command("s").matches(.command("s")))
        #expect(!DialogKeyEquivalent.command("s").matches(.command("r")))
        #expect(DialogKeyEquivalent.cancel.matches(.cancel))
    }

    @Test func buttonsAreOrderedTheMacWay() {
        let buttons = [
            DialogButtonSpec(id: "tryAgain", title: "Try Again", role: .default),
            DialogButtonSpec(id: "skip", title: "Skip"),
            DialogButtonSpec(id: "cancel", title: "Cancel", role: .cancel),
            DialogButtonSpec(id: "disk", title: "Open Disk Utility", role: .auxiliary),
        ]
        #expect(DialogButtonSpec.macOrder(buttons).map(\.id) == ["disk", "skip", "cancel", "tryAgain"])
        #expect(buttons[0].effectiveKeyEquivalent == .defaultAction)
        #expect(buttons[1].effectiveKeyEquivalent == .none)
        #expect(buttons[2].effectiveKeyEquivalent == .cancel)
    }

    @Test func dialogButtonsCarryTheirSpecification() {
        let spec = DialogButtonSpec(id: "delete", title: "Delete", role: .destructive, symbolName: "trash", help: "Deletes it")
        let button = DialogButton(spec: spec, target: nil, action: nil)
        #expect(button.title == "Delete")
        #expect(button.hasDestructiveAction)
        #expect(button.keyEquivalent.isEmpty)
        #expect(button.image != nil)
        #expect(button.accessibilityHelp() == "Deletes it")
        #expect(button.accessibilityIdentifier() == "dialog.button.delete")
        button.layoutSubtreeIfNeeded()
        #expect(button.fittingSize.width >= DialogMetrics.minimumButtonWidth)
    }

    // MARK: Sessions

    @Test func sessionsPresentFinishAndDismiss() async {
        let host = RecordingDialogHost()
        let window = NSPanel()
        let session = DialogSession<String>(window: window, host: host, placement: .applicationModal)
        var presented = false
        session.onPresented = { presented = true }
        host.onPresent = { _ in session.finish("done") }
        let result = await session.run(cancelResult: "cancel")
        #expect(result == "done")
        #expect(presented)
        #expect(host.presentations.count == 1)
        #expect(host.presentations[0].placement == .applicationModal)
        #expect(host.dismissedWindows.first === window)
        #expect(session.isFinished)
        #expect(!session.isPresented)
    }

    @Test func cancellingTheCallingTaskDismissesTheDialog() async throws {
        let host = RecordingDialogHost()
        let window = NSPanel()
        let session = DialogSession<String>(window: window, host: host, placement: .window)
        let task = Task { await session.run(cancelResult: "cancelled") }
        try await eventuallyOnMain { host.visible.count == 1 }
        task.cancel()
        #expect(await task.value == "cancelled")
        #expect(host.visible.isEmpty)
        #expect(host.dismissedWindows.count == 1)
    }

    @Test func anAlreadyCancelledTaskNeverShowsTheDialog() async {
        let host = RecordingDialogHost()
        let session = DialogSession<String>(window: NSPanel(), host: host, placement: .window)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await session.run(cancelResult: "cancelled")
        }
        #expect(await task.value == "cancelled")
        #expect(host.presentations.isEmpty)
    }

    @Test func aResultBeforeTheRunIsReturnedWithoutPresenting() async {
        let host = RecordingDialogHost()
        let session = DialogSession<Int>(window: NSPanel(), host: host, placement: .window)
        session.finish(7)
        #expect(await session.run(cancelResult: 0) == 7)
        #expect(host.presentations.isEmpty)
    }

    // MARK: Dialog windows

    @Test func dialogWindowsRouteCancelKeysToTheCancelButton() {
        final class Target: NSObject {
            var presses = 0
            @objc func press(_ sender: Any?) { presses += 1 }
        }
        let target = Target()
        let cancel = DialogButton(spec: DialogButtonSpec(id: "cancel", title: "Cancel", role: .cancel), target: target, action: #selector(Target.press(_:)))
        let content = NSStackView(views: [cancel])
        let window = DialogWindow(contentView: content, title: "Test")
        window.cancelButton = cancel
        #expect(window.performKeyEquivalent(with: Keys.escape))
        #expect(target.presses == 1)
        #expect(window.performKeyEquivalent(with: Keys.commandPeriod))
        #expect(target.presses == 2)
        window.cancelOperation(nil)
        #expect(target.presses == 3)
        #expect(window.accessibilitySubrole() == .dialog)
        #expect(window.title == "Test")
        #expect(!window.isReleasedWhenClosed)
    }

    @Test func keyHandlersRunBeforeTheButtons() {
        final class Target: NSObject {
            var presses = 0
            @objc func press(_ sender: Any?) { presses += 1 }
        }
        let target = Target()
        let primary = DialogButton(spec: DialogButtonSpec(id: "ok", title: "OK", role: .default), target: target, action: #selector(Target.press(_:)))
        let window = DialogWindow(contentView: NSStackView(views: [primary]), title: "Test")
        var keys: [DialogKey] = []
        window.keyHandler = { key in
            keys.append(key)
            return key == .defaultAction
        }
        #expect(window.performKeyEquivalent(with: Keys.returnKey))
        #expect(target.presses == 0)
        window.keyHandler = nil
        #expect(window.performKeyEquivalent(with: Keys.returnKey))
        #expect(target.presses == 1)
        #expect(keys == [.defaultAction])
    }

    @Test func nameFieldsOfDialogsUseTheVerbatimFieldEditor() {
        let field = NSTextField()
        let cell = FileNameTextFieldCell(textCell: "")
        cell.isEditable = true
        field.cell = cell
        let window = DialogWindow(contentView: NSStackView(views: [field]), title: "Test")
        #expect(field.window === window)
        #expect(cell.fieldEditor(for: field) is FileNameFieldEditor)
    }

    // MARK: Forms (A11Y-G083)

    /// A form value keeps the width of its line next to shorter content in the same column (a
    /// grid column and the stacks in it pull themselves to their narrowest content): squeezed,
    /// its second line would be cut off. Its wrapping width still caps it.
    @Test func aFormValueKeepsTheWidthOfItsLineNextToShorterContent() {
        let form = FormGridView(valueWidth: 400)
        func legend(_ value: NSView) -> NSStackView {
            let swatch = NSView()
            swatch.translatesAutoresizingMaskIntoConstraints = false
            swatch.widthAnchor.constraint(equalToConstant: 12).isActive = true
            swatch.heightAnchor.constraint(equalToConstant: 12).isActive = true
            return FormGridView.row([swatch, value], spacing: 6)
        }
        let used = FormGridView.value("1.050.000.000.000 Bytes  977 GB", width: 380)
        let free = FormGridView.value("900.000.000.000 Bytes  838 GB", width: 380)
        let capacity = FormGridView.value("2.000.000.000.000 Bytes  1,81 TB", width: 400)
        let wrapped = FormGridView.value(String(repeating: "Freier Speicher ", count: 12), width: 400)
        form.addRow("used", label: "Belegter Speicher:", value: legend(used))
        form.addRow("free", label: "Freier Speicher:", value: legend(free))
        form.addRow("capacity", label: "Speicherkapazität:", value: capacity)
        form.addRow("note", label: "Notiz:", value: wrapped)
        form.addValueOnlyRow("settings", value: NSButton(title: "Einstellungen", target: nil, action: nil))
        for field in [used, free, capacity, wrapped] { field.font = .systemFont(ofSize: 29.25) }
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 600))
        window.contentView = content
        content.addSubview(form)
        NSLayoutConstraint.activate([form.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
                                     form.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
                                     form.topAnchor.constraint(equalTo: content.topAnchor, constant: 20)])
        content.layoutSubtreeIfNeeded()
        for field in [used, free, capacity] {
            #expect(field.frame.width >= field.intrinsicContentSize.width - 0.5, "“\(field.stringValue)”: \(field.frame.width) < \(field.intrinsicContentSize.width)")
        }
        #expect(wrapped.frame.width <= wrapped.preferredMaxLayoutWidth + 8, "a long value wraps at its width")
        #expect(wrapped.frame.height >= wrapped.intrinsicContentSize.height - 0.5 && wrapped.intrinsicContentSize.height > used.intrinsicContentSize.height)
        #expect(used.contentCompressionResistancePriority(for: .horizontal) > .defaultHigh)
        #expect(form.fittingSize.width >= used.convert(used.bounds, to: form).maxX - 0.5, "the form's fitting size holds the value")
    }

    // MARK: Placement (§5.4)

    final class FakeOperationsWindow: OperationsWindowProviding {
        let operationsWindow: NSWindow = NSPanel()
        var isOperationsWindowVisible = false
        var shownForDecision = 0
        func showOperationsWindowForDecision() {
            shownForDecision += 1
            isOperationsWindowVisible = true
        }
    }

    @Test func jobDialogsPreferTheVisibleOperationsWindow() {
        let browser = VisibleWindowProbe()
        let browserID = UUID()
        let operations = FakeOperationsWindow()
        let resolver = DialogPlacementResolver(browserWindow: { $0 == browserID ? browser : nil }, operationsWindow: operations)
        let job = DialogAnchor(windowID: browserID, jobID: UUID())
        #expect(resolver.placement(for: job) == .sheet(parent: browser))
        operations.isOperationsWindowVisible = true
        #expect(resolver.placement(for: job) == .sheet(parent: operations.operationsWindow))
    }

    @Test func jobDialogsWithoutAWindowShowTheOperationsWindow() {
        let operations = FakeOperationsWindow()
        let resolver = DialogPlacementResolver(operationsWindow: operations)
        #expect(resolver.placement(for: DialogAnchor(jobID: UUID())) == .sheet(parent: operations.operationsWindow))
        #expect(operations.shownForDecision == 1)
    }

    @Test func otherDialogsAreSheetsOnTheirWindowOrAppModal() {
        let browser = VisibleWindowProbe()
        let id = UUID()
        let resolver = DialogPlacementResolver(browserWindow: { $0 == id ? browser : nil })
        #expect(resolver.placement(for: .window(id)) == .sheet(parent: browser))
        #expect(resolver.placement(for: .window(UUID())) == .applicationModal)
        #expect(resolver.placement(for: .application) == .applicationModal)
        #expect(resolver.placement(for: DialogAnchor(jobID: UUID())) == .applicationModal)
    }

    // MARK: Formatting

    @Test func formattingFollowsTheSettingsAndTheLanguage() async throws {
        var settings = AppSettings()
        settings[AppSettings.Keys.viewSizeUnits] = .binary
        let english = LocalizationOverride.withLanguage("en") { DialogFormatter(settings: settings) }
        #expect(english.size(3_435_973_837) == "3.20 GB")
        #expect(english.percent(0.456) == "46%")
        #expect(english.count(4_812) == "4,812")
        let german = LocalizationOverride.withLanguage("de") { DialogFormatter(settings: settings) }
        #expect(german.size(3_435_973_837) == "3,20 GB")
        #expect(german.percent(0.45) == "45\u{00A0}%")
        #expect(german.count(4_812) == "4.812")
        // A scale factor reads as set; progress percentages stay within 0…100 (A11Y-G081).
        #expect(english.scalePercent(2.25) == "225%")
        #expect(german.scalePercent(2.25) == "225\u{00A0}%")
        #expect(german.scalePercent(0.85) == "85\u{00A0}%")
        #expect(english.percent(2.25) == "100%")
        settings[AppSettings.Keys.viewSizeUnits] = .decimal
        let decimal = LocalizationOverride.withLanguage("en") { DialogFormatter(settings: settings) }
        #expect(decimal.size(3_210_000_000) == "3.21 GB")
    }

    @Test func spokenDurationsUseTheWindowsRounding() {
        let english = LocalizationOverride.withLanguage("en") { DialogFormatter(settings: AppSettings()) }
        #expect(english.spokenDuration(3) == "5 seconds")
        #expect(english.spokenDuration(52) == "55 seconds")
        #expect(english.spokenDuration(125) == "2 minutes")
        #expect(english.spokenDuration(3_900) == "1 hour, 5 minutes")
        #expect(english.spokenDuration(7_200) == "2 hours")
        let german = LocalizationOverride.withLanguage("de") { DialogFormatter(settings: AppSettings()) }
        #expect(german.spokenDuration(125) == "2 Minuten")
    }
}

/// A window that reports itself visible without being on screen.
final class VisibleWindowProbe: NSWindow {
    override var isVisible: Bool { true }
}
