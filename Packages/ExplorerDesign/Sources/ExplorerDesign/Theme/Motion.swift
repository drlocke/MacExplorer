import AppKit
import ExplorerPreview
import Foundation

/// The animation inventory with its Reduce Motion fallbacks (A11Y-G100, VIEW-146).
///
/// Motion is reduced while macOS *Reduce motion* is on or `accessibility.reduceMotion = always`.
/// Every animation site of the app is a ``Site`` with a normal and a reduced ``Behavior``;
/// ``standardSites`` is the A11Y-G100 table, and a feature that adds an animation registers its
/// site with ``register(_:)``. ``validationIssues()`` (run by `MotionRegistryTests`) fails for a
/// site without a reduced variant, and for reduced variants that still move content.
///
/// Call sites never pick durations themselves: they ask ``duration(for:level:)``,
/// ``animate(_:level:changes:completion:)``, ``tableAnimation(for:level:)`` or
/// ``crossfade(_:level:on:)``, which return duration 0 / no animation while motion is reduced.
@MainActor
public enum Motion {
    /// The motion level.
    public enum Level: String, Hashable, Sendable, CaseIterable {
        /// Full animations.
        case full
        /// Reduced: fades of at most 0.15 s, no movement.
        case reduced
        /// No animation at all.
        case none
    }

    /// What an animation site does.
    public enum Behavior: Hashable, Sendable {
        /// Movement, resizing or scaling over `duration` seconds.
        case animate(duration: TimeInterval)
        /// A cross-fade over `duration` seconds.
        case crossfade(duration: TimeInterval)
        /// A fade in or out over `duration` seconds.
        case fade(duration: TimeInterval)
        /// A blinking highlight (spring-loading flash) with `count` blinks.
        case blink(count: Int)
        /// One static highlight (reduced spring-loading flash).
        case staticHighlight
        /// No animation; the final state appears at once.
        case instant
        /// The content follows the pointer or fingers (direct manipulation stays under Reduce Motion).
        case directManipulation
        /// The system draws and adapts the animation itself (system progress indicators, sidebar).
        case system

        /// The duration the behavior animates for (0 for instant, static and system behaviors).
        public var duration: TimeInterval {
            switch self {
            case .animate(let duration), .crossfade(let duration), .fade(let duration): duration
            case .blink(let count): Double(count) * 0.2
            case .staticHighlight, .instant, .directManipulation, .system: 0
            }
        }

        /// Whether the behavior moves or resizes content on its own.
        public var moves: Bool {
            if case .animate = self { return true }
            if case .blink = self { return true }
            return false
        }
    }

    /// One animation site of the inventory.
    public struct Site: Hashable, Sendable, Identifiable {
        /// A stable identifier ("tab.reorder").
        public let id: String
        /// The feature that owns the site (TAB-016 …).
        public let featureID: String
        /// The behavior with full motion.
        public let normal: Behavior
        /// The behavior with reduced motion; `nil` is a registration error.
        public let reduced: Behavior?

        /// A site.
        public init(id: String, featureID: String, normal: Behavior, reduced: Behavior?) {
            self.id = id
            self.featureID = featureID
            self.normal = normal
            self.reduced = reduced
        }

        /// The behavior at a motion level.
        public func behavior(at level: Level) -> Behavior {
            switch level {
            case .full: normal
            case .reduced: reduced ?? .instant
            case .none: normal == .directManipulation || normal == .system ? normal : .instant
            }
        }
    }

    /// The maximum duration of a reduced fade (A11Y-G100).
    public static let maximumReducedFade: TimeInterval = 0.15

    // MARK: The A11Y-G100 inventory

    /// Tab slide while reordering (TAB-016).
    public static let tabReorder = Site(id: "tab.reorder", featureID: "TAB-016", normal: .animate(duration: 0.25), reduced: .instant)
    /// Tab tear-out into a window (TAB-017).
    public static let tabTearOut = Site(id: "tab.tearOut", featureID: "TAB-017", normal: .directManipulation, reduced: .directManipulation)
    /// New and closed tabs grow and shrink (TAB-003, TAB-004).
    public static let tabInsertRemove = Site(id: "tab.insertRemove", featureID: "TAB-003", normal: .animate(duration: 0.2), reduced: .crossfade(duration: 0.1))
    /// Tab overflow scrolling (TAB-024).
    public static let tabOverflowScroll = Site(id: "tab.overflowScroll", featureID: "TAB-024", normal: .animate(duration: 0.2), reduced: .instant)
    /// The spring-loading flash (PANE-027, A11Y-G064).
    public static let springLoadingFlash = Site(id: "dnd.springLoadingFlash", featureID: "A11Y-G064", normal: .blink(count: 2), reduced: .staticHighlight)
    /// Group collapse and expand (VIEW-052).
    public static let groupCollapse = Site(id: "view.groupCollapse", featureID: "VIEW-052", normal: .animate(duration: 0.2), reduced: .instant)
    /// Home section collapse (PANE-040).
    public static let homeSectionCollapse = Site(id: "home.sectionCollapse", featureID: "PANE-040", normal: .animate(duration: 0.2), reduced: .instant)
    /// Rows inserted and removed on refresh (VIEW-204).
    public static let rowInsertRemove = Site(id: "view.rowInsertRemove", featureID: "VIEW-204", normal: .animate(duration: 0.2), reduced: .instant)
    /// The most inserted plus removed rows or items one update animates (VIEW-204): larger
    /// bursts (500 files created at once) appear without insert and remove animations.
    public static let maximumAnimatedRowChanges = 100
    /// Icon to thumbnail swap (VIEW-157): ExplorerPreview's `ThumbnailViews.crossfadeDuration`
    /// (0.15 s), so item views, Gallery and the panes fade alike.
    public static let thumbnailSwap = Site(id: "view.thumbnailSwap", featureID: "VIEW-157",
                                           normal: .crossfade(duration: ThumbnailViews.crossfadeDuration), reduced: .instant)
    /// Icon size zoom (VIEW-011).
    public static let iconZoom = Site(id: "view.iconZoom", featureID: "VIEW-011", normal: .animate(duration: 0.15), reduced: .instant)
    /// Layout switch (VIEW-001).
    public static let layoutSwitch = Site(id: "view.layoutSwitch", featureID: "VIEW-001", normal: .crossfade(duration: 0.2), reduced: .instant)
    /// Quick Look open and close (A11Y-G017).
    public static let quickLookZoom = Site(id: "quickLook.zoom", featureID: "A11Y-G017", normal: .animate(duration: 0.25), reduced: .fade(duration: 0.15))
    /// Swipe navigation (NAV-101).
    public static let swipeNavigation = Site(id: "nav.swipe", featureID: "NAV-101", normal: .directManipulation, reduced: .directManipulation)
    /// Swipe navigation completion.
    public static let swipeCompletion = Site(id: "nav.swipeCompletion", featureID: "NAV-101", normal: .animate(duration: 0.2), reduced: .fade(duration: 0.15))
    /// Progress window "More details" (OPS-042).
    public static let progressDetails = Site(id: "ops.progressDetails", featureID: "OPS-042", normal: .animate(duration: 0.2), reduced: .instant)
    /// Progress bars (OPS-041), system drawn.
    public static let progressBar = Site(id: "ops.progressBar", featureID: "OPS-041", normal: .system, reduced: .system)
    /// Breadcrumb overflow and edit-mode switch (NAV area).
    public static let breadcrumbSwitch = Site(id: "nav.breadcrumbSwitch", featureID: "NAV-010", normal: .crossfade(duration: 0.15), reduced: .instant)
    /// Drag cancel slide-back (OPS-037).
    public static let dragSlideBack = Site(id: "dnd.slideBack", featureID: "OPS-037", normal: .animate(duration: 0.25), reduced: .instant)
    /// The drop-description HUD (OPS-024).
    public static let dropDescriptionHUD = Site(id: "dnd.dropDescription", featureID: "OPS-024", normal: .fade(duration: 0.12), reduced: .instant)
    /// Infotips and popovers (VIEW-170).
    public static let infoTip = Site(id: "view.infoTip", featureID: "VIEW-170", normal: .fade(duration: 0.15), reduced: .instant)
    /// Gallery scrubber jump (PANE-057).
    public static let galleryScrubberJump = Site(id: "gallery.scrubberJump", featureID: "PANE-057", normal: .animate(duration: 0.3), reduced: .instant)
    /// Scroll-to-item (`scrollToItems`, `scrollRowToVisible`).
    public static let scrollToItem = Site(id: "view.scrollToItem", featureID: "A11Y-G100", normal: .animate(duration: 0.2), reduced: .instant)
    /// Home card hover lift.
    public static let homeCardHover = Site(id: "home.cardHover", featureID: "PANE-040", normal: .animate(duration: 0.12), reduced: .instant)
    /// Sidebar show/hide and Liquid Glass morphing (system).
    public static let sidebarToggle = Site(id: "window.sidebar", featureID: "A11Y-G100", normal: .system, reduced: .system)

    /// The A11Y-G100 inventory.
    public static let standardSites: [Site] = [
        tabReorder, tabTearOut, tabInsertRemove, tabOverflowScroll, springLoadingFlash, groupCollapse, homeSectionCollapse,
        rowInsertRemove, thumbnailSwap, iconZoom, layoutSwitch, quickLookZoom, swipeNavigation, swipeCompletion, progressDetails,
        progressBar, breadcrumbSwitch, dragSlideBack, dropDescriptionHUD, infoTip, galleryScrubberJump, scrollToItem,
        homeCardHover, sidebarToggle,
    ]

    // MARK: Registry

    private static var registeredSites: [String: Site] = Dictionary(uniqueKeysWithValues: standardSites.map { ($0.id, $0) })

    /// Every registered site (the inventory plus sites registered by features), sorted by ID.
    public static var sites: [Site] { registeredSites.values.sorted { $0.id < $1.id } }

    /// Registers an animation site; a site with the same ID is replaced.
    @discardableResult
    public static func register(_ site: Site) -> Site {
        registeredSites[site.id] = site
        return site
    }

    /// Registers a site from its parts.
    @discardableResult
    public static func register(site id: String, featureID: String, normal: Behavior, reduced: Behavior?) -> Site {
        register(Site(id: id, featureID: featureID, normal: normal, reduced: reduced))
    }

    /// Removes a registered site (tests clean up their own registrations).
    public static func unregister(_ id: String) {
        registeredSites[id] = nil
    }

    /// The problems of the registry: sites without a reduced variant, reduced variants that
    /// move content, and reduced fades longer than 0.15 s.
    public static func validationIssues() -> [String] {
        var issues: [String] = []
        for site in sites {
            guard let reduced = site.reduced else {
                issues.append("\(site.id): no reduced variant")
                continue
            }
            if reduced.moves { issues.append("\(site.id): the reduced variant moves content") }
            switch reduced {
            case .fade(let duration), .crossfade(let duration):
                if duration > maximumReducedFade { issues.append("\(site.id): reduced fade \(duration) s > 0.15 s") }
            default:
                break
            }
        }
        return issues
    }

    // MARK: Level and call-site helpers

    /// The motion level of an environment.
    public static func level(in environment: AccessibilityEnvironment) -> Level {
        environment.reducesMotion ? .reduced : .full
    }

    /// The duration a site animates for at a level.
    public static func duration(for site: Site, level: Level) -> TimeInterval {
        site.behavior(at: level).duration
    }

    /// Whether a site animates at all at a level.
    public static func animates(_ site: Site, level: Level) -> Bool {
        duration(for: site, level: level) > 0
    }

    /// Runs `changes` inside an `NSAnimationContext` group with the site's duration; the
    /// duration is 0 (changes apply at once) while motion is reduced to `.instant`.
    public static func animate(_ site: Site, level: Level, changes: (NSAnimationContext) -> Void, completion: (@MainActor () -> Void)? = nil) {
        let duration = duration(for: site, level: level)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.allowsImplicitAnimation = duration > 0
            changes(context)
        } completionHandler: {
            if let completion { MainActor.assumeIsolated { completion() } }
        }
    }

    /// The table-view insert/remove animation of a site: `.effectFade`/`.slideDown` with full
    /// motion, none while reduced (VIEW-204).
    public static func tableAnimation(for site: Site, level: Level, inserting: Bool = true) -> NSTableView.AnimationOptions {
        guard animates(site, level: level), site.behavior(at: level).moves else {
            return site.behavior(at: level).duration > 0 ? .effectFade : []
        }
        return inserting ? [.effectFade, .slideDown] : [.effectFade, .slideUp]
    }

    /// Adds a cross-fade transition to `layer` before its contents change; nothing while the
    /// site is instant at `level`.
    public static func crossfade(_ site: Site, level: Level, on layer: CALayer?) {
        guard let layer else { return }
        let duration = duration(for: site, level: level)
        guard duration > 0 else { return }
        let transition = CATransition()
        transition.type = .fade
        transition.duration = duration
        layer.add(transition, forKey: "motion.\(site.id)")
    }
}
