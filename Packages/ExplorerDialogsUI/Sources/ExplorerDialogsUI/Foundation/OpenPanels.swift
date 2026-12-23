import AppKit
import Foundation
import UniformTypeIdentifiers

/// What an open panel may choose.
public enum OpenPanelPurpose: Hashable, Sendable {
    /// An image or `.icns` file (Customize ▸ Choose File…, Change Icon ▸ Images; PANE-139, PANE-140).
    case image
    /// An application (Choose Application ▸ Browse…, Opens with ▸ Other…; CMD-202, PANE-110),
    /// starting in `/Applications`.
    case application
    /// Any item (Select New Original…, PANE-154).
    case anyItem
    /// A file with exported automatic rules (RULE-011).
    case rulesFile
}

/// Shows the system open panel as a sheet. The dialogs never create `NSOpenPanel` themselves,
/// so they run off-screen in tests with a recording implementation.
@MainActor
public protocol OpenPanelPresenting: AnyObject {
    /// Lets the user choose one item for `purpose`; `nil` = cancelled.
    func chooseItem(for purpose: OpenPanelPurpose, prompt: String?, parent: NSWindow?) async -> URL?
}

/// The production open panels (sheets on the dialog window).
public final class SystemOpenPanels: OpenPanelPresenting {
    /// Panels.
    public init() {}

    public func chooseItem(for purpose: OpenPanelPurpose, prompt: String?, parent: NSWindow?) async -> URL? {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.resolvesAliases = purpose != .anyItem
        switch purpose {
        case .image:
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowedContentTypes = [.image, .icns]
        case .application:
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowedContentTypes = [.application]
            panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
            panel.treatsFilePackagesAsDirectories = false
        case .anyItem:
            panel.canChooseDirectories = true
            panel.canChooseFiles = true
        case .rulesFile:
            panel.canChooseDirectories = false
            panel.canChooseFiles = true
            panel.allowedContentTypes = [.json]
        }
        if let prompt { panel.prompt = prompt }
        let response: NSApplication.ModalResponse
        if let parent {
            response = await panel.beginSheetModal(for: parent)
        } else {
            response = panel.runModal()
        }
        return response == .OK ? panel.url : nil
    }
}
