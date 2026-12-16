import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerFileSystem
import ExplorerModel
import ExplorerPreview
import Foundation

/// Another app's progress on the item in Properties ▸ General (MAC-G051): "Being downloaded by
/// another app (45%)" / „Wird von einer anderen App geladen (45 %)“ for downloads and AirDrop,
/// "Being written by another app (45%)" for other publishers, the publisher's description below
/// it, [Pause]/[Resume] only for pausable progress and [Cancel] only for cancellable progress.
/// The row follows the model's ``ForeignProgressCenter`` (which observes the visible folders)
/// and disappears when the publisher finishes or the item is renamed.
final class ForeignProgressRow: NSObject {
    /// The progress text.
    let textLabel: NSTextField
    /// The publisher's description ("12 MB of 80 MB — 2 minutes remaining").
    let detailLabel: NSTextField
    /// [Pause] / [Resume].
    let pauseButton: NSButton
    /// [Cancel].
    let cancelButton: NSButton
    /// The row's view (text, description and buttons).
    let view: NSStackView
    /// The progress shown, `nil` while no other app reports one.
    private(set) var progress: PreviewForeignProgress?
    /// Called when the row appears or disappears.
    var onVisibilityChange: ((Bool) -> Void)?
    private weak var center: ForeignProgressCenter?
    private var item: FileItem?
    private var snapshotID: UUID?
    private var isPaused = false
    private var tracker: ObservationTracker?

    init(width: CGFloat) {
        textLabel = FormGridView.value(width: width)
        textLabel.setAccessibilityIdentifier("properties.foreignProgress")
        detailLabel = FormGridView.note("", width: width)
        detailLabel.setAccessibilityIdentifier("properties.foreignProgress.detail")
        pauseButton = makeButton(loc("ops.progress.pause"), identifier: "properties.foreignProgress.pause", target: nil, action: nil)
        cancelButton = makeButton(loc("dialog.cancel"), identifier: "properties.foreignProgress.cancel", target: nil, action: nil)
        for button in [pauseButton, cancelButton] { button.controlSize = .small }
        let buttons = FormGridView.row([pauseButton, cancelButton], spacing: DialogMetrics.buttonSpacing)
        view = FormGridView.column([textLabel, detailLabel, buttons], spacing: 4)
        super.init()
        pauseButton.target = self
        pauseButton.action = #selector(pausePressed(_:))
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
    }

    /// Follows the foreign progress of `item` (`nil` for several items, volumes and missing
    /// items). The row updates whenever the center's snapshots change.
    func follow(_ item: FileItem?, in center: ForeignProgressCenter) {
        guard item?.url != self.item?.url || self.center !== center else { return }
        self.item = item
        self.center = center
        tracker?.invalidate()
        tracker = ObservationTracker.track { [weak self] in self?.update() }
    }

    /// Reads the snapshot of the item and shows it.
    func update() {
        let snapshot = item.flatMap { center?.progress(of: $0) }
        if snapshot?.id != snapshotID {
            snapshotID = snapshot?.id
            isPaused = false
        }
        let wasShown = progress != nil
        progress = snapshot.map { snapshot in
            PreviewForeignProgress(activity: PreviewForeignProgress.activity(fileOperationKind: snapshot.fileOperationKind),
                                   fraction: snapshot.isIndeterminate ? nil : snapshot.fraction,
                                   additionalDescription: snapshot.additionalDescription, isCancellable: snapshot.isCancellable,
                                   isPausable: snapshot.isPausable, isPaused: isPaused)
        }
        if let progress {
            textLabel.stringValue = progress.text
            detailLabel.stringValue = progress.additionalDescription ?? ""
            detailLabel.isHidden = progress.additionalDescription == nil
            pauseButton.isHidden = !progress.isPausable
            pauseButton.title = progress.isPaused ? loc("ops.progress.resume") : loc("ops.progress.pause")
            cancelButton.isHidden = !progress.isCancellable
            pauseButton.superview?.isHidden = !progress.isPausable && !progress.isCancellable
        }
        if wasShown != (progress != nil) { onVisibilityChange?(progress != nil) }
    }

    /// [Pause] / [Resume]: the publisher's pause or resume handler runs.
    @objc func pausePressed(_ sender: Any?) {
        guard let item, let center, progress?.isPausable == true else { return }
        if isPaused { center.resume(item) } else { center.pause(item) }
        isPaused.toggle()
        update()
    }

    /// [Cancel]: the publisher's cancellation handler runs.
    @objc func cancelPressed(_ sender: Any?) {
        guard let item, let center, progress?.isCancellable == true else { return }
        center.cancel(item)
    }
}
