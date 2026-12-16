import AppKit
import Foundation
import Observation

/// The system scroll bar preferences for custom scrolling surfaces (A11Y-G102).
///
/// System Settings ▸ Appearance ▸ *Show scroll bars* is `NSScroller.preferredScrollerStyle`
/// (legacy = "Always"); *Click in the scroll bar to* is `AppleScrollerPagingBehavior`. Standard
/// scroll views follow automatically — no code forces the overlay style. Custom surfaces ask:
/// the tab strip overflow shows permanent ◀ ▶ buttons with "Always" and reveals them only on
/// hover or overflow otherwise; the Gallery scrubber is always visible with "Always".
/// The observer updates live on `NSScroller.preferredScrollerStyleDidChangeNotification`.
@Observable
@MainActor
public final class ScrollerStyleObserver {
    /// What a click in a custom scroll track does.
    public enum PagingBehavior: String, Hashable, Sendable {
        /// Jump to the next page (default).
        case nextPage
        /// Jump to the clicked spot.
        case clickedSpot
    }

    /// Reads the preferences (tests inject fixed values).
    @MainActor
    public protocol Source: AnyObject {
        /// The preferred scroller style.
        func preferredStyle() -> NSScroller.Style
        /// Whether a click in the track jumps to the clicked spot.
        func jumpsToClickedSpot() -> Bool
    }

    /// The system source.
    @MainActor
    public final class SystemSource: Source {
        /// The global preference of *Click in the scroll bar to*.
        public static let pagingKey = "AppleScrollerPagingBehavior"

        /// The system source.
        public init() {}

        public func preferredStyle() -> NSScroller.Style { NSScroller.preferredScrollerStyle }

        public func jumpsToClickedSpot() -> Bool {
            let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
            switch global?[Self.pagingKey] {
            case let value as Bool: return value
            case let value as NSNumber: return value.boolValue
            case let value as String: return (value as NSString).boolValue
            default: return false
            }
        }
    }

    /// The preferred scroller style.
    public private(set) var style: NSScroller.Style
    /// The click behaviour of custom tracks.
    public private(set) var pagingBehavior: PagingBehavior

    private let source: any Source
    @ObservationIgnored private var token: (any NSObjectProtocol)?
    @ObservationIgnored private let notificationCenter: NotificationCenter

    /// An observer that updates on the system notification.
    public init(source: (any Source)? = nil, notificationCenter: NotificationCenter = .default) {
        let resolved = source ?? SystemSource()
        self.source = resolved
        self.notificationCenter = notificationCenter
        style = resolved.preferredStyle()
        pagingBehavior = resolved.jumpsToClickedSpot() ? .clickedSpot : .nextPage
        let box = HandlerBox { [weak self] in self?.refresh() }
        token = notificationCenter.addObserver(forName: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil, queue: .main,
                                               using: Self.delivery(box))
    }

    isolated deinit {
        if let token { notificationCenter.removeObserver(token) }
    }

    /// Re-reads the preferences.
    public func refresh() {
        let newStyle = source.preferredStyle()
        if newStyle != style { style = newStyle }
        let newPaging: PagingBehavior = source.jumpsToClickedSpot() ? .clickedSpot : .nextPage
        if newPaging != pagingBehavior { pagingBehavior = newPaging }
    }

    /// "Show scroll bars: Always" (legacy scrollers take layout space).
    public var showsScrollBarsAlways: Bool { style == .legacy }

    /// Whether the tab strip shows its ◀ ▶ scroll buttons: permanently while overflowing with
    /// "Always", else only while overflowing and hovered.
    public func showsTabScrollButtons(isOverflowing: Bool, isHovered: Bool) -> Bool {
        guard isOverflowing else { return false }
        return showsScrollBarsAlways || isHovered
    }

    /// Whether the Gallery scrubber is visible: always with "Always", else while scrolling or hovered.
    public func showsGalleryScrubber(isScrolling: Bool, isHovered: Bool) -> Bool {
        showsScrollBarsAlways || isScrolling || isHovered
    }

    private nonisolated static func delivery(_ box: HandlerBox) -> @Sendable (Notification) -> Void {
        { _ in box.deliverOnMain() }
    }
}
