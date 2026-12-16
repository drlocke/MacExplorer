import AppKit
import CoreServices
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerPreview
import Foundation

/// Decides whether an application accepts dropped files (OPS-031). Production asks Launch
/// Services; tests inject a table.
@MainActor
public protocol ApplicationDropValidating: AnyObject {
    /// Whether `application` can open every one of `urls`.
    func canOpen(_ urls: [URL], with application: URL) -> Bool
}

/// ``ApplicationDropValidating`` over `LSCanURLAcceptURL` (the Launch Services database is
/// in memory; no file of the dragged items is read). Results are cached per application and
/// type for the lifetime of a drag.
@MainActor
public final class LaunchServicesDropValidator: ApplicationDropValidating {
    private var cache: [String: Bool] = [:]

    /// A validator.
    public init() {}

    public func canOpen(_ urls: [URL], with application: URL) -> Bool {
        guard !urls.isEmpty else { return false }
        for url in urls {
            let key = application.path + "|" + url.pathExtension.lowercased() + "|" + (url.hasDirectoryPath ? "/" : "")
            if let cached = cache[key] {
                if !cached { return false }
                continue
            }
            var accepts = DarwinBoolean(false)
            let status = LSCanURLAcceptURL(url as CFURL, application as CFURL, .all, .acceptDefault, &accepts)
            let result = status == noErr && accepts.boolValue
            cache[key] = result
            if !result { return false }
        }
        return true
    }

    /// Forgets the cached answers (a new drag starts).
    public func reset() {
        cache.removeAll()
    }
}

/// Tells whether a folder belongs to another user (DEV-162). The access-denied page of such a
/// folder is Windows' "You don't currently have permission to access this folder" page with Open
/// as Administrator (Read-Only) and Get Access Permanently…; the user's own folders keep the
/// NAV-G023 placeholders. The app answers from the folder's owner, tests inject a table.
public nonisolated protocol FolderOwnershipChecking: Sendable {
    /// Whether `folder` is owned by a user other than the one MacExplorer runs as; `nil` when
    /// its owner cannot be read. Called off the main actor; it must not block for long.
    func isOwnedByAnotherUser(_ folder: URL) async -> Bool?
}

/// The user-interface services every browser view of the app shares, injected by the composition
/// root (the App target) and by tests. Nothing here is per tab.
@MainActor
public final class BrowserEnvironment {
    /// The accessibility state (Reduce Motion, Increase Contrast, Slow Keys …).
    public let accessibility: AccessibilityEnvironment
    /// The app's text scale (View ▸ Text Size, A11Y-G081).
    public let textScale: TextScale
    /// The F-key display preference ("fn F2" in menus); `nil` shows plain F-keys.
    public let functionKeys: FunctionKeyPreference?
    /// Icons and thumbnails (ExplorerPreview's services in production, fakes in tests).
    public var imageProvider: (any ItemImageProviding)?
    /// Folder icons with their contents in the icon layouts (VIEW-155): ExplorerPreview's
    /// `FolderThumbnailComposer` in production; `nil` shows plain folder icons.
    public var folderPreviews: (any FolderPreviewProviding)?
    /// The drop-description HUD shared by every drop target (OPS-024).
    public let dropDescription: DropDescriptionPanel
    /// Receives the drop description of a drag over the item views for the window's status bar
    /// (OPS-024: the status bar shows the same text as the HUD): the text while a drag hovers a
    /// valid target with `files.drag.showDropDescription` on, `nil` when it leaves, ends or is
    /// refused. The app forwards it to the chrome's drop status (`ChromeDropStatus.set(_:windowID:)`).
    public var dropStatusChanged: (@MainActor (_ text: String?, _ windowID: UUID?) -> Void)?
    /// Shows context menus (tests record the menus instead of tracking them).
    public var menuPopper: (any ContextMenuPresenter.MenuPopping)?
    /// The timed interactions (A11Y-G065).
    public var timing: InteractionTiming
    /// Whether applications accept dropped files (OPS-031).
    public var applicationDropValidator: any ApplicationDropValidating
    /// Whether a denied folder belongs to another user (DEV-162); `nil` (the default) shows the
    /// NAV-G023 placeholders for every denied folder.
    public var folderOwnership: (any FolderOwnershipChecking)?
    /// The dynamic context-menu sections the app supplies (Open With, Send To, Quick Actions,
    /// Tags …); BrowserUI adds the Share section itself. Called when a menu is built; the
    /// providers run when their submenu opens and never do synchronous disk I/O.
    public var contextMenuSections: (@MainActor (ContextMenuTarget, CommandContext) -> ContextMenuDynamicSections)?
    /// The system Quick Look panel (tests inject a fake panel).
    public var quickLookPanelProvider: @MainActor () -> (any QuickLookPanelProtocol)?
    /// The Quick Look panel while it is visible, without creating it: tab switches and focus
    /// changes ask it to find its controller again (MAC-G001).
    public var visibleQuickLookPanel: @MainActor () -> (any QuickLookPanelProtocol)?
    /// Performs a key equivalent through the menu bar: ⌘ keys the Quick Look panel forwards
    /// reach the menu so validation applies (MAC-G003; tests inject a menu).
    public var performMenuKeyEquivalent: @MainActor (NSEvent) -> Bool = { NSApp.mainMenu?.performKeyEquivalent(with: $0) ?? false }
    /// Shares files dropped on the drop tray (DEV-140; the system sharing services, tests record).
    var shareFromDropTray: @MainActor (DropTrayView.Target, [URL]) -> Bool = { DropTargetController.share($0, urls: $1) }
    /// Whether the system reports Reduce Motion for Quick Look zooms (tests inject a value).
    public var previewConditions: PreviewSystemConditions
    /// The app-wide cache of tab views (VIEWS-G283).
    public let viewCache: BrowserViewCache
    /// The system scroller style (overlay insets, A11Y-G103).
    public let scrollerStyle: ScrollerStyleObserver
    /// The swipe settings of the system (NAV-101; tests inject a value).
    public var swipeTrackingEnabled: () -> Bool
    /// Sees every accessibility notification the browser views post (tests record them; the
    /// notifications themselves always go to `NSAccessibility.post`).
    public var accessibilityNotificationObserver: (@MainActor (AnyObject, NSAccessibility.Notification) -> Void)?

    /// An environment; everything has a production default.
    public init(
        accessibility: AccessibilityEnvironment = .shared,
        textScale: TextScale = TextScale(),
        functionKeys: FunctionKeyPreference? = nil,
        imageProvider: (any ItemImageProviding)? = nil,
        folderPreviews: (any FolderPreviewProviding)? = nil,
        dropDescription: DropDescriptionPanel? = nil,
        menuPopper: (any ContextMenuPresenter.MenuPopping)? = nil,
        timing: InteractionTiming = InteractionTiming(),
        applicationDropValidator: (any ApplicationDropValidating)? = nil,
        quickLookPanelProvider: @escaping @MainActor () -> (any QuickLookPanelProtocol)? = { SystemQuickLookPanel.shared() },
        previewConditions: PreviewSystemConditions = .live,
        viewCache: BrowserViewCache? = nil,
        scrollerStyle: ScrollerStyleObserver? = nil,
        swipeTrackingEnabled: @escaping () -> Bool = { NSEvent.isSwipeTrackingFromScrollEventsEnabled }
    ) {
        self.accessibility = accessibility
        self.textScale = textScale
        self.functionKeys = functionKeys
        self.imageProvider = imageProvider
        self.folderPreviews = folderPreviews
        self.dropDescription = dropDescription ?? DropDescriptionPanel(environment: accessibility)
        self.menuPopper = menuPopper
        self.timing = timing
        self.applicationDropValidator = applicationDropValidator ?? LaunchServicesDropValidator()
        self.quickLookPanelProvider = quickLookPanelProvider
        visibleQuickLookPanel = {
            guard SystemQuickLookPanel.exists, let panel = SystemQuickLookPanel.shared(), panel.isVisible else { return nil }
            return panel
        }
        self.previewConditions = previewConditions
        self.viewCache = viewCache ?? BrowserViewCache()
        self.scrollerStyle = scrollerStyle ?? ScrollerStyleObserver()
        self.swipeTrackingEnabled = swipeTrackingEnabled
    }

    /// The formatter of shortcut texts in menus and tooltips.
    public var keyFormatter: KeyEquivalentFormatter {
        functionKeys?.formatter ?? KeyEquivalentFormatter(usesStandardFunctionKeys: true)
    }

    /// The typography of the current text scale.
    public var typography: Typography { textScale.typography }
}
