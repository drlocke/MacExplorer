import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import SwiftUI

/// The hosting view of the details pane: a labelled group that is the pane's F6 stop.
@MainActor
final class DetailsPaneHostingView: NSHostingView<DetailsPaneView> {
    /// The accessibility environment (Keyboard navigation).
    var environment: AccessibilityEnvironment?

    override var acceptsFirstResponder: Bool { true }
    /// F6 focuses the pane in every mode; ⇥ enters it only with Keyboard navigation (A11Y-G047).
    override var canBecomeKeyView: Bool { !isHidden && ChromeFocus.tabReachesControls(environment) }
}

/// The details pane (PANE-069 … PANE-079) in the trailing split item: SwiftUI content in an
/// `NSHostingView` over ``DetailsPaneModel``. The pane follows the selection only while it is
/// shown.
@MainActor
public final class DetailsPaneViewController: NSViewController {
    /// The model.
    public let model: DetailsPaneModel
    let dependencies: ChromeDependencies

    /// A pane for a window.
    public init(windowModel: WindowModel, dependencies: ChromeDependencies, activities: ChromeActivityCenter = ChromeActivityCenter()) {
        model = DetailsPaneModel(windowModel: windowModel, dependencies: dependencies, activities: activities)
        self.dependencies = dependencies
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    public override func loadView() {
        let hosting = DetailsPaneHostingView(rootView: DetailsPaneView(model: model, imageProvider: dependencies.imageProvider, environment: dependencies.environment,
                                                                       pasteboard: dependencies.pasteboard, textScale: dependencies.textScale, anchor: { _ in nil }))
        hosting.rootView = DetailsPaneView(model: model, imageProvider: dependencies.imageProvider, environment: dependencies.environment,
                                           pasteboard: dependencies.pasteboard, textScale: dependencies.textScale) { [weak hosting] frame in
            guard let hosting, let contentView = hosting.window?.contentView else { return nil }
            // SwiftUI's global space is the window's content, top-left origin.
            return NSRect(x: frame.minX, y: contentView.bounds.height - frame.maxY, width: frame.width, height: frame.height)
        }
        hosting.environment = dependencies.environment
        hosting.setAccessibilityIdentifier("detailsPane")
        hosting.frame = NSRect(x: 0, y: 0, width: 300, height: 500)
        view = hosting
    }

    /// Starts or stops following the selection.
    public func setActive(_ active: Bool) {
        model.setActive(active)
    }

    /// Moves keyboard focus into the pane (F6).
    @discardableResult
    public func focusContent() -> Bool {
        guard let window = view.window else { return false }
        return window.makeFirstResponder(view)
    }
}
