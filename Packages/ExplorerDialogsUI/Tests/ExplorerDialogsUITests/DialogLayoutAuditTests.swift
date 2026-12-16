import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerOperations
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// The layout and accessibility audit of the form sheets in both languages (§5.4, §5.7, HIG):
/// every control lies inside the window margins (the German texts are longer), the button row
/// ends at the trailing margin, every control has a VoiceOver label, and the key view loop
/// reaches every editable control from the initial first responder.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogLayoutAuditTests {
    /// The sheets under audit (built in the current language).
    static func sheets() -> [(name: String, window: NSWindow)] {
        let home = URL(filePath: "/Users/alex", directoryHint: .isDirectory)
        let connect = ConnectToServerSheet(model: ConnectToServerModel(request: ConnectToServerRequest(recentServers: [URL(string: "smb://nas/Projects")!])))
        let location = AddNetworkLocationSheet(model: AddNetworkLocationModel())
        let extract = ExtractArchiveSheet(model: ExtractArchiveModel(request: ExtractArchiveRequest(
            archive: URL(filePath: "/Users/alex/Downloads/Budget.zip"), suggestedDestination: URL(filePath: "/Users/alex/Downloads/Budget"),
            showsFilesWhenComplete: true), homeDirectory: home), chooser: RecordingFolderChooser())
        let create = CreateArchiveSheet(model: CreateArchiveModel(request: CreateArchiveRequest(
            items: [URL(filePath: "/Users/alex/Documents/Budget.xlsx")], destinationFolder: URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory),
            suggestedBaseName: "Budget", lastOptions: .default), includesMacMetadata: false, tools: tools(zstd: false)),
            chooser: RecordingFolderChooser(), homeDirectory: home)
        create.moreOptions.isExpanded = true
        let template = NewFromTemplateSheet(model: NewFromTemplateModel(request: NewFromTemplateRequest(
            destination: URL(filePath: "/Users/alex/Documents"), templates: [.builtIn(.textDocument), .builtIn(.markdownDocument), .builtIn(.compressedFolder)])))
        let columns = [ColumnSetting(.name, width: 250), ColumnSetting(.dateModified, width: 130), ColumnSetting(.size, width: 90)]
        let choose = ChooseDetailsSheet(request: ChooseDetailsRequest(location: .folder(URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory)),
                                                                      columns: columns))
        let items = ["IMG_0001.jpg", "Holiday photo.jpg"].map { FileItem(url: URL(filePath: "/Users/alex/Pictures/\($0)"), kind: .file, typeDescription: "JPEG image") }
        let rename = BulkRenameSheet(request: BulkRenameRequest(items: items, lastRules: []), nameRules: .apfs)
        return [("connect", connect.window), ("networkLocation", location.window), ("extract", extract.window), ("createArchive", create.window),
                ("newFromTemplate", template.window), ("chooseDetails", choose.window), ("bulkRename", rename.window)]
    }

    /// The visible controls of a view tree (a hidden ancestor hides its subtree).
    static func controls(in view: NSView) -> [NSView] {
        guard !view.isHidden else { return [] }
        if view is NSControl || view is NSScrollView { return [view] }
        return view.subviews.flatMap { controls(in: $0) }
    }

    /// A readable identification of a control for failure messages.
    static func describe(_ view: NSView) -> String {
        let title = (view as? NSButton)?.title ?? (view as? NSTextField)?.stringValue ?? ""
        return "\(type(of: view)) “\(title)” \(view.accessibilityIdentifier())"
    }

    @Test(arguments: ["en", "de"]) func everyControlStaysInsideTheMarginsAndTheButtonsEndAtTheTrailingMargin(language: String) throws {
        try withLanguage(language) {
            for (name, window) in Self.sheets() {
                let content = try #require(window.contentView)
                content.layoutSubtreeIfNeeded()
                // The window fits its content (nothing is cut off at the trailing or bottom edge).
                #expect(content.bounds.width >= content.fittingSize.width - 0.5, "\(name) is narrower than its content")
                let limit = DialogMetrics.margin - 3
                for control in Self.controls(in: content) {
                    let frame = content.convert(control.alignmentRect(forFrame: control.frame), from: control.superview)
                    #expect(frame.minX >= limit - 0.5, "\(name): \(Self.describe(control)) starts at \(frame.minX)")
                    #expect(frame.maxX <= content.bounds.width - limit + 0.5, "\(name): \(Self.describe(control)) ends at \(frame.maxX) of \(content.bounds.width)")
                }
                // The default button sits in the trailing corner.
                if let defaultButton = Self.controls(in: content).compactMap({ $0 as? DialogButton }).first(where: { $0.keyEquivalent == "\r" }) {
                    let frame = content.convert(defaultButton.alignmentRect(forFrame: defaultButton.frame), from: defaultButton.superview)
                    #expect(abs(frame.maxX - (content.bounds.width - DialogMetrics.margin)) <= 3, "\(name): the default button ends at \(frame.maxX)")
                }
            }
        }
    }

    @Test(arguments: ["en", "de"]) func everyControlHasAVoiceOverLabel(language: String) throws {
        try withLanguage(language) {
            for (name, window) in Self.sheets() {
                let content = try #require(window.contentView)
                for control in Self.controls(in: content) {
                    // Static labels are text, not controls VoiceOver needs a label for.
                    if let field = control as? NSTextField, !field.isEditable { continue }
                    if control is NSScrollView { continue }
                    let label = control.accessibilityLabel() ?? ""
                    let title = (control as? NSButton)?.title ?? ""
                    let titled = control.accessibilityTitleUIElement() != nil
                    #expect(!label.isEmpty || !title.isEmpty || titled, "\(name): \(Self.describe(control)) has no VoiceOver label")
                }
                #expect(!(window.accessibilityTitle() ?? window.title).isEmpty, "\(name) has no window title")
            }
        }
    }

    @Test func theKeyViewLoopReachesEveryEditableControl() throws {
        for (name, window) in Self.sheets() {
            let content = try #require(window.contentView)
            window.recalculateKeyViewLoop()
            let editable = Self.controls(in: content).filter { control in
                if let field = control as? NSTextField { return field.isEditable && field.isEnabled }
                return control is NSPopUpButton || control is NSComboBox
            }
            #expect(!editable.isEmpty || name == "newFromTemplate", "\(name) has no editable control")
            let start = try #require(window.initialFirstResponder ?? editable.first, "\(name) has no first responder")
            var reached: [NSView] = []
            var next: NSView? = start
            for _ in 0..<200 {
                guard let current = next else { break }
                if reached.contains(where: { $0 === current }) { break }
                reached.append(current)
                next = current.nextKeyView
            }
            for control in editable {
                #expect(reached.contains { $0 === control || control.isDescendant(of: $0) }, "\(name): \(Self.describe(control)) is not in the key view loop")
            }
        }
    }
}
