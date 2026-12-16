import AppKit
import ExplorerCore
import Foundation

/// The Windows drop menu (OPS-025): shown at the drop point after a secondary-button drag that
/// started in MacExplorer, with ⌃⌥ held at the drop, or on every drop with
/// `keyboard.alwaysAskOnDrop`.
///
/// Items in Windows order: Copy Here, Move Here, Create Alias Here, Extract Here (only when
/// archives are dragged), separator, Cancel. The operation a plain drop would perform is bold.
/// Nothing happens until a choice is made; Cancel, ⎋ and a click outside the menu report
/// ``Choice/cancel``. It is a standard `NSMenu`, so arrow keys, type-select and VoiceOver work.
///
/// `performDragOperation` returns `true` at once and calls ``present(at:in:defaultChoice:includesExtractHere:completion:)``;
/// the menu appears on the next main-queue turn, after the drag session has ended.
@MainActor
public enum DropMenu {
    /// A choice of the drop menu.
    public enum Choice: String, Hashable, Sendable, CaseIterable {
        /// Copy Here.
        case copy
        /// Move Here.
        case move
        /// Create Alias Here.
        case createAlias
        /// Extract Here (`archive.extractHere`).
        case extractHere
        /// Cancel: nothing happens.
        case cancel

        /// The localized title.
        public var title: String {
            switch self {
            case .copy: loc("design.dropMenu.copyHere")
            case .move: loc("design.dropMenu.moveHere")
            case .createAlias: loc("design.dropMenu.aliasHere")
            case .extractHere: CommandCatalog.title(of: .archiveExtractHere)
            case .cancel: loc("design.dropMenu.cancel")
            }
        }

        /// The choice matching a plain drop's operation (OPS-022): move, copy or alias.
        public init?(_ operation: DropDescription.Operation) {
            switch operation {
            case .move: self = .move
            case .copy, .copyIntoArchive: self = .copy
            case .createAlias: self = .createAlias
            case .openWith, .moveToTrash: return nil
            }
        }
    }

    /// Whether a drop shows the menu: a secondary-button drag from MacExplorer, ⌃⌥ held at the
    /// drop, or `keyboard.alwaysAskOnDrop`.
    public static func shouldAsk(isSecondaryButtonDrag: Bool, modifierFlags: NSEvent.ModifierFlags, alwaysAskOnDrop: Bool) -> Bool {
        let flags = modifierFlags.intersection(.deviceIndependentFlagsMask)
        return isSecondaryButtonDrag || alwaysAskOnDrop || (flags.contains(.control) && flags.contains(.option))
    }

    /// The choices in menu order (Cancel after a separator).
    public static func choices(includesExtractHere: Bool) -> [Choice] {
        includesExtractHere ? [.copy, .move, .createAlias, .extractHere, .cancel] : [.copy, .move, .createAlias, .cancel]
    }

    /// Builds the menu; `completion` receives the choice (``Choice/cancel`` when the menu closes
    /// without one).
    public static func makeMenu(defaultChoice: Choice?, includesExtractHere: Bool, completion: @escaping @MainActor (Choice) -> Void) -> NSMenu {
        let handler = DropMenuHandler(completion: completion)
        let menu = DropMenuNSMenu(handler: handler)
        for choice in choices(includesExtractHere: includesExtractHere) {
            if choice == .cancel { menu.addItem(.separator()) }
            let item = NSMenuItem(title: choice.title, action: #selector(DropMenuHandler.choose(_:)), keyEquivalent: "")
            item.target = handler
            item.representedObject = choice.rawValue
            item.identifier = NSUserInterfaceItemIdentifier("dropMenu.\(choice.rawValue)")
            if choice == defaultChoice { item.attributedTitle = ContextMenuController.boldTitle(choice.title) }
            menu.addItem(item)
        }
        return menu
    }

    /// Shows the drop menu at `point` (in `view`) on the next main-queue turn.
    public static func present(at point: NSPoint, in view: NSView, defaultChoice: Choice?, includesExtractHere: Bool,
                               popper: (any ContextMenuPresenter.MenuPopping)? = nil, completion: @escaping @MainActor (Choice) -> Void) {
        let menu = makeMenu(defaultChoice: defaultChoice, includesExtractHere: includesExtractHere, completion: completion)
        let shower = popper ?? SystemMenuPopper()
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                shower.popUp(menu, at: point, in: view, highlightsFirstItem: false)
            }
        }
    }
}

/// Keeps the handler alive for the lifetime of the menu.
nonisolated final class DropMenuNSMenu: NSMenu {
    let handler: DropMenuHandler?

    @MainActor
    init(handler: DropMenuHandler) {
        self.handler = handler
        super.init(title: "")
        autoenablesItems = false
        delegate = handler
    }

    required init(coder: NSCoder) {
        handler = nil
        super.init(coder: coder)
    }
}

/// Reports the chosen item, or Cancel when the menu closes without a choice.
@MainActor
final class DropMenuHandler: NSObject, NSMenuDelegate {
    private let completion: @MainActor (DropMenu.Choice) -> Void
    private var hasReported = false

    init(completion: @escaping @MainActor (DropMenu.Choice) -> Void) {
        self.completion = completion
    }

    @objc func choose(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let choice = DropMenu.Choice(rawValue: raw) else { return }
        report(choice)
    }

    func menuDidClose(_ menu: NSMenu) {
        // The item action runs after menuDidClose; report Cancel only if no item was chosen.
        // The block keeps the handler alive until then.
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.report(.cancel) }
        }
    }

    func report(_ choice: DropMenu.Choice) {
        guard !hasReported else { return }
        hasReported = true
        completion(choice)
    }
}
