import AppKit
import ExplorerCore
import Foundation

/// The accessibility custom actions of an item (A11Y-G008, A11Y-G063).
///
/// Order: Open, Quick Look, Open in New Tab (folders), Pin to Quick Access (where offered),
/// Rename, Copy, Cut, Paste Into Folder (folders, only while the clipboard holds files), Copy as
/// Path, Move to Trash, Show in Enclosing Folder (search results, Home, Recent), Properties,
/// Show Context Menu. Names are the command titles of the catalog without the ellipsis, word for
/// word, so Voice Control users can say them; with the item inside a multi-selection the
/// count-aware titles are used ("Cut 3 Items" / „3 Objekte ausschneiden“) and the action acts on
/// the whole selection. Actions whose handler reports them hidden or unavailable are not listed
/// (no Rename on a read-only volume); handler title overrides apply ("Unpin from Quick Access").
/// Rebuild the actions whenever the state changes.
public enum AXItemActions {
    /// What decides the list.
    public struct Context: Hashable, Sendable {
        /// The item is a folder (Open in New Tab, Paste Into Folder).
        public var isFolder: Bool
        /// The number of items the actions act on: 1, or the selection size when the item is
        /// part of a multi-selection.
        public var targetCount: Int
        /// The clipboard holds files (Paste Into Folder).
        public var clipboardHasFiles: Bool
        /// The surface lists items from elsewhere: search results, Home, Recent (Show in
        /// Enclosing Folder).
        public var showsEnclosingFolder: Bool
        /// The surface offers pinning (Home, navigation pane, folders).
        public var offersPinning: Bool

        /// A context.
        public init(isFolder: Bool, targetCount: Int = 1, clipboardHasFiles: Bool = false, showsEnclosingFolder: Bool = false,
                    offersPinning: Bool = false) {
            self.isFolder = isFolder
            self.targetCount = max(1, targetCount)
            self.clipboardHasFiles = clipboardHasFiles
            self.showsEnclosingFolder = showsEnclosingFolder
            self.offersPinning = offersPinning
        }
    }

    /// One action.
    public struct Action: Hashable, Sendable {
        /// The command it performs.
        public var command: CommandID
        /// The action name.
        public var name: String
    }

    /// The commands of the list in order, before the handler states.
    public static func commands(for context: Context) -> [CommandID] {
        var list: [CommandID] = [.fileOpen, .fileQuickLook]
        if context.isFolder { list.append(.fileOpenInNewTab) }
        if context.offersPinning { list.append(.filePinToQuickAccess) }
        list.append(contentsOf: [.fileRename, .editCopy, .editCut])
        if context.isFolder, context.clipboardHasFiles { list.append(.editPaste) }
        list.append(contentsOf: [.editCopyAsPath, .fileMoveToTrash])
        if context.showsEnclosingFolder { list.append(.fileOpenFileLocation) }
        list.append(contentsOf: [.fileProperties, .windowShowContextMenu])
        return list
    }

    /// The actions after the handler states.
    @MainActor
    public static func actions(for context: Context, commands source: any MenuCommandSource) -> [Action] {
        commands(for: context).compactMap { command in
            let state = source.state(for: command)
            guard !state.isHidden, state.isEnabled else { return nil }
            return Action(command: command, name: name(of: command, state: state, context: context))
        }
    }

    /// The action name of a command: the handler's title, "Paste Into Folder" for Paste, the
    /// count-aware title in a multi-selection, else the catalog title — without the ellipsis.
    @MainActor
    public static func name(of command: CommandID, state: MenuItemState = MenuItemState(), context: Context) -> String {
        var layoutTitle: CommandDescriptor.TitleSelection?
        if command == .editPaste {
            layoutTitle = .variant(.pasteIntoFolder)
        } else if context.targetCount > 1, CommandCatalog.descriptor(for: command)?.parameterizedTitles.contains(.count) == true {
            layoutTitle = .count(context.targetCount)
        }
        return AccessibleControlLabel.removingEllipsis(state.title(for: command, layoutTitle: layoutTitle))
    }

    /// The `NSAccessibilityCustomAction`s: each handler performs the command through the source
    /// (which targets the item or its selection) and returns whether it ran.
    @MainActor
    public static func makeCustomActions(for context: Context, commands source: any MenuCommandSource) -> [NSAccessibilityCustomAction] {
        actions(for: context, commands: source).map { action in
            let command = action.command
            return NSAccessibilityCustomAction(name: action.name) { [weak source] in
                MainActor.assumeIsolated { source?.perform(command, payload: nil) ?? false }
            }
        }
    }
}
