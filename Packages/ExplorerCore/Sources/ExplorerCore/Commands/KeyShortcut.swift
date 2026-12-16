import Foundation

/// One key binding of a command: a canonical ``KeyChord`` plus how and where it is dispatched
/// (Appendix A §1.4).
///
/// - ``Kind/character``: a menu key equivalent (scope W by default). It fires whenever a browser
///   window is key, also while a text field edits; handlers validate against the editing context.
/// - ``Kind/responder``: handled in `keyDown(with:)`/`doCommand(by:)` of the views of its scope,
///   never while a text field is first responder (unless the scope *is* that field). Menus show
///   the key only while they are open (D-21).
/// - ``Kind/physical(keyCode:)``: a system-wide hotkey registered by physical key code (scope G).
///
/// Which binding a menu shows is derived, not stored: the first ``Kind/character`` binding of a
/// command in scope W is its visible key equivalent, every further one is a hidden alternate
/// (`[H]` in the catalog). `[⌥]` alternates are separate commands related through ``MenuLayout``.
public struct KeyShortcut: Hashable, Sendable, CustomStringConvertible {
    /// How a binding is dispatched.
    public enum Kind: Hashable, Sendable {
        /// A menu key equivalent.
        case character
        /// A system-wide hotkey registered by physical key code.
        case physical(keyCode: UInt16)
        /// Handled by the views of the scope in `keyDown(with:)`/`doCommand(by:)`.
        case responder
    }

    /// The focus scope a binding acts in (Appendix A §1.4 and §3). The raw values are the
    /// `@scope` suffixes of the `KeyBindings.json` grammar.
    public enum Scope: String, CaseIterable, Hashable, Sendable, Codable {
        /// W: any MacExplorer browser window is key (menu key equivalents).
        case window
        /// L: the browser views (item list, navigation tree, tab strip, breadcrumb, command bar,
        /// status bar, pane chrome), never a text field.
        case browser = "list"
        /// I: the item list only.
        case itemList = "items"
        /// N: the navigation tree only.
        case navigationTree = "tree"
        /// TS: the tab strip.
        case tabStrip = "tabs"
        /// BC: the breadcrumb (not editing).
        case breadcrumb
        /// CB: the command bar.
        case commandBar = "commandbar"
        /// GH: a focused group header in the item list.
        case groupHeader = "groupheader"
        /// SH: a focused Home section header.
        case sectionHeader = "sectionheader"
        /// G: system-wide hotkey while MacExplorer runs.
        case global
        /// A: the address field while it edits.
        case addressField = "address"
        /// S: the search field.
        case searchField = "search"
        /// R: the rename field.
        case renameField = "rename"
        /// P: a Properties window is key.
        case properties
        /// QL: the Quick Look panel is key.
        case quickLook = "quicklook"
        /// D: an alert, dialog or sheet.
        case dialog
        /// OP: the File Operations window.
        case fileOperations = "operations"
        /// SS: the slide show.
        case slideShow = "slideshow"
        /// MP: a focused media preview in the preview pane.
        case mediaPreview = "media"
        /// DR: during a drag MacExplorer started.
        case drag

        /// The abbreviation used by Appendix A (`W`, `L`, `I`, `N`, `G`, `QL` …).
        public var abbreviation: String {
            switch self {
            case .window: "W"
            case .browser: "L"
            case .itemList: "I"
            case .navigationTree: "N"
            case .tabStrip: "TS"
            case .breadcrumb: "BC"
            case .commandBar: "CB"
            case .groupHeader: "GH"
            case .sectionHeader: "SH"
            case .global: "G"
            case .addressField: "A"
            case .searchField: "S"
            case .renameField: "R"
            case .properties: "P"
            case .quickLook: "QL"
            case .dialog: "D"
            case .fileOperations: "OP"
            case .slideShow: "SS"
            case .mediaPreview: "MP"
            case .drag: "DR"
            }
        }

        /// The localized name of the scope (Keyboard Shortcuts window, Settings ▸ Keyboard).
        public var title: String { locDynamic(titleKey) }

        var titleKey: String {
            switch self {
            case .window: locKey("shortcut.scope.window")
            case .browser: locKey("shortcut.scope.browser")
            case .itemList: locKey("shortcut.scope.itemList")
            case .navigationTree: locKey("shortcut.scope.navigationTree")
            case .tabStrip: locKey("shortcut.scope.tabStrip")
            case .breadcrumb: locKey("shortcut.scope.breadcrumb")
            case .commandBar: locKey("shortcut.scope.commandBar")
            case .groupHeader: locKey("shortcut.scope.groupHeader")
            case .sectionHeader: locKey("shortcut.scope.sectionHeader")
            case .global: locKey("shortcut.scope.global")
            case .addressField: locKey("shortcut.scope.addressField")
            case .searchField: locKey("shortcut.scope.searchField")
            case .renameField: locKey("shortcut.scope.renameField")
            case .properties: locKey("shortcut.scope.properties")
            case .quickLook: locKey("shortcut.scope.quickLook")
            case .dialog: locKey("shortcut.scope.dialog")
            case .fileOperations: locKey("shortcut.scope.fileOperations")
            case .slideShow: locKey("shortcut.scope.slideShow")
            case .mediaPreview: locKey("shortcut.scope.mediaPreview")
            case .drag: locKey("shortcut.scope.drag")
            }
        }

        /// The views covered by ``browser`` (L).
        public var isBrowserView: Bool {
            switch self {
            case .browser, .itemList, .navigationTree, .tabStrip, .breadcrumb, .commandBar, .groupHeader, .sectionHeader: true
            default: false
            }
        }

        /// The text fields of the browser window (A, S, R).
        public var isTextField: Bool {
            self == .addressField || self == .searchField || self == .renameField
        }

        /// Scopes whose window or sheet matches its keys before the main menu (P, QL, D, OP, SS)
        /// or that are separate interaction modes (MP, DR).
        public var isSeparateInteraction: Bool {
            switch self {
            case .properties, .quickLook, .dialog, .fileOperations, .slideShow, .mediaPreview, .drag: true
            default: false
            }
        }

        /// The kind a binding of this scope has unless stated otherwise.
        public func defaultKind(for chord: KeyChord) -> Kind {
            switch self {
            case .window: .character
            case .global: .physical(keyCode: chord.usVirtualKeyCode ?? 0)
            default: .responder
            }
        }

        /// True when the two scopes can be active for the same key press: equal scopes, or L and
        /// one of the browser views it contains.
        public func overlaps(_ other: Scope) -> Bool {
            if self == other { return true }
            if self == .browser { return other.isBrowserView }
            if other == .browser { return isBrowserView }
            return false
        }

        /// The scopes whose responder bindings apply when this scope has the focus, most
        /// specific first (the item list also runs the L bindings).
        public var responderChain: [Scope] {
            isBrowserView && self != .browser ? [self, .browser] : [self]
        }
    }

    /// The location a binding is active in (the `[Tr]` notation of Appendix A).
    public enum Location: String, CaseIterable, Hashable, Sendable, Codable {
        /// Active everywhere; a ``trash`` binding with the same chord shadows it inside the Trash.
        case anywhere
        /// Active only while the active location is the Trash.
        case trash
        /// Active everywhere except in the Trash (Finder preset: `⌦` does nothing there).
        case outsideTrash = "outsidetrash"

        /// True when the binding is active in the given location.
        public func isActive(inTrash: Bool) -> Bool {
            switch self {
            case .anywhere: true
            case .trash: inTrash
            case .outsideTrash: !inTrash
            }
        }

        /// True when two bindings with these locations can fire for the same key press. A
        /// ``trash`` binding deliberately shadows an ``anywhere`` binding (not a conflict).
        public func collides(with other: Location) -> Bool {
            switch (self, other) {
            case (.anywhere, .anywhere), (.trash, .trash), (.outsideTrash, .outsideTrash): true
            case (.anywhere, .outsideTrash), (.outsideTrash, .anywhere): true
            default: false
            }
        }
    }

    /// The canonical chord.
    public var chord: KeyChord
    /// The focus scope the binding acts in.
    public var scope: Scope
    /// How the binding is dispatched.
    public var kind: Kind
    /// Where the binding is active (everywhere, only or never in the Trash).
    public var location: Location

    /// Creates a binding; `kind` defaults to the scope's ``Scope/defaultKind(for:)``.
    public init(_ chord: KeyChord, scope: Scope = .window, kind: Kind? = nil, location: Location = .anywhere) {
        self.chord = chord
        self.scope = scope
        self.kind = kind ?? scope.defaultKind(for: chord)
        self.location = location
    }

    /// True for menu key equivalents.
    public var isMenuKeyEquivalent: Bool { kind == .character }

    /// True for system-wide hotkeys.
    public var isGlobal: Bool {
        if case .physical = kind { return true }
        return false
    }

    /// Hidden `=` alternates of `+` bindings opt out of automatic key-equivalent localization
    /// so that US users can press `⌘=` without ⇧ (Appendix A §1.3 rule 12, MENUS-G4).
    public var allowsAutomaticKeyEquivalentLocalization: Bool {
        chord.key != .character("=")
    }

    /// The chord as shown to the user (canonical US form, see ``KeyChord/displayString(showsFunctionKeyPrefix:)``).
    public func displayString(showsFunctionKeyPrefix: Bool = false) -> String {
        chord.displayString(showsFunctionKeyPrefix: showsFunctionKeyPrefix)
    }

    public var description: String { grammar }

    /// True when this binding and `other` can be triggered by the same key press in the same
    /// focus state, so that one of them would never fire (Appendix A §1.3 rule 13). Documented
    /// reuse is not a collision: a field scope (A, S, R) receives a W chord through forwarding,
    /// windows and sheets of P, QL, D, OP, SS match before the main menu, a more specific browser
    /// scope (a focused group header inside the item list, the item list inside L) handles its
    /// keys before its container (§3.4: Space is Quick Look in the list and "select the group" on
    /// a group header), and a ``Location/trash`` binding shadows an ``Location/anywhere`` binding
    /// inside the Trash.
    public func collides(with other: KeyShortcut) -> Bool {
        guard chord == other.chord, location.collides(with: other.location) else { return false }
        if isGlobal || other.isGlobal { return true }
        switch (kind, other.kind) {
        case (.character, .character):
            let lhsWindowWide = scope == .window
            let rhsWindowWide = other.scope == .window
            if lhsWindowWide || rhsWindowWide { return true }
            return scope == other.scope
        case (.character, .responder):
            return Self.menuShadows(responderScope: other.scope)
        case (.responder, .character):
            return Self.menuShadows(responderScope: scope)
        case (.responder, .responder):
            return scope == other.scope
        default:
            return false
        }
    }

    /// A menu key equivalent consumes the key before the responder of these scopes sees it.
    private static func menuShadows(responderScope scope: Scope) -> Bool {
        scope == .window || scope.isBrowserView
    }
}

// MARK: - Grammar

public extension KeyShortcut {
    /// Parses a binding of the `KeyBindings.json` grammar: a ``KeyChord`` grammar string followed
    /// by an optional `@scope` (raw value of ``Scope``, default `window`) and an optional
    /// `@trash` / `@outsidetrash` location, for example `"f2"`, `"return@list"`,
    /// `"forwarddelete@list@trash"`. Returns `nil` when the text is malformed.
    init?(grammar text: String) {
        let parts = text.split(separator: "@", omittingEmptySubsequences: false).map(String.init)
        guard let chordText = parts.first, let chord = KeyChord(grammar: chordText), parts.count <= 3 else { return nil }
        var scope: Scope = .window
        var location: Location = .anywhere
        var sawScope = false
        var sawLocation = false
        for suffix in parts.dropFirst() {
            if !sawScope, !sawLocation, let parsed = Scope(rawValue: suffix) {
                scope = parsed
                sawScope = true
            } else if !sawLocation, let parsed = Location(rawValue: suffix), parsed != .anywhere {
                location = parsed
                sawLocation = true
            } else {
                return nil
            }
        }
        self.init(chord, scope: scope, location: location)
    }

    /// The binding in the `KeyBindings.json` grammar; default scope and location are omitted.
    var grammar: String {
        var text = chord.grammar
        if scope != .window { text += "@" + scope.rawValue }
        if location != .anywhere { text += "@" + location.rawValue }
        return text
    }
}

extension KeyShortcut: Codable {
    /// Encoded as its grammar string (`"opt+cmd+e@global"`).
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let shortcut = KeyShortcut(grammar: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Malformed key binding \(text)")
        }
        self = shortcut
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(grammar)
    }
}
