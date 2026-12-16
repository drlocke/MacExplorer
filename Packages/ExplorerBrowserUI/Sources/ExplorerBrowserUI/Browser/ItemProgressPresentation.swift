import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import Foundation

/// The progress an item view shows for an item that is still being written.
///
/// - Another app's progress (MAC-G051, published through `NSProgress` and observed by the
///   Model's `ForeignProgressCenter`): a browser download, a copy by another app. Icon, Tiles and
///   Content draw a thin bar over the icon and, when the publisher can cancel, an (x) button;
///   Details shows the bar, the percentage and the publisher's description in the Status column;
///   the name is dimmed; VoiceOver hears "<name>, downloading, 45 percent".
/// - One of MacExplorer's own transfers that still writes the item under its final name
///   (OPS-G005, the Model's in-flight rows): the row is dimmed and a progress ring is drawn on
///   its icon; it cannot be renamed until the item is published.
///
/// The overlay is keyed by the item's path, so a renamed item drops it (MAC-G051).
struct ItemProgressPresentation: Equatable {
    /// Where the progress comes from.
    enum Source: Equatable {
        /// Another app's progress.
        case foreign(isDownloading: Bool, description: String?, isCancellable: Bool, isPausable: Bool)
        /// A MacExplorer transfer writing the item (OPS-G005).
        case inFlight
    }

    /// 0…1; `nil` while indeterminate.
    var fraction: Double?
    /// The source.
    var source: Source

    /// The progress of an item of `tab`, `nil` when nothing writes it.
    @MainActor
    static func of(_ item: FileItem, in tab: TabModel) -> ItemProgressPresentation? {
        if let fraction = tab.contents.inFlightProgress(of: item.id) {
            return ItemProgressPresentation(fraction: min(max(fraction, 0), 1), source: .inFlight)
        }
        guard let snapshot = tab.app.foreignProgress.progress(of: item) else { return nil }
        let operation = snapshot.fileOperationKind
        let isDownloading = operation == Progress.FileOperationKind.downloading.rawValue
            || operation == Progress.FileOperationKind.receiving.rawValue
        let description = snapshot.additionalDescription.flatMap { $0.isEmpty ? nil : $0 }
        return ItemProgressPresentation(fraction: snapshot.isIndeterminate ? nil : min(max(snapshot.fraction, 0), 1),
                                        source: .foreign(isDownloading: isDownloading, description: description,
                                                         isCancellable: snapshot.isCancellable, isPausable: snapshot.isPausable))
    }

    /// Whether it is another app's progress.
    var isForeign: Bool {
        if case .foreign = source { return true }
        return false
    }

    /// The overlay of the item's icon: a bar (another app) or a ring (MacExplorer's transfer).
    var overlay: ItemProgressOverlay {
        switch source {
        case .foreign(_, _, let isCancellable, _): ItemProgressOverlay(style: .bar, fraction: fraction, isCancellable: isCancellable)
        case .inFlight: ItemProgressOverlay(style: .ring, fraction: fraction ?? 0)
        }
    }

    /// The whole percent done (`nil` while indeterminate).
    var percent: Int? { fraction.map { Int(($0 * 100).rounded(.down)) } }

    /// The spoken state after the item's name: "downloading, 45 percent" /
    /// „wird geladen, 45 Prozent“ (MAC-G051), "being written by another app, 45 percent", or
    /// "being written, 45 percent" for MacExplorer's own transfer.
    var spokenState: String {
        let percent = percent.map(String.init)
        switch source {
        case .foreign(let isDownloading, _, _, _):
            if isDownloading { return percent.map { loc("progress.spoken.downloading \($0)") } ?? loc("progress.spoken.downloading.indeterminate") }
            return percent.map { loc("progress.spoken.writing \($0)") } ?? loc("progress.spoken.writing.indeterminate")
        case .inFlight:
            return loc("progress.spoken.inFlight \(percent ?? "0")")
        }
    }

    /// The Status column's text (MAC-G051): the percentage and the publisher's description
    /// ("45 % — 12 MB of 80 MB — 2 minutes remaining"); indeterminate, the description or what
    /// happens.
    var statusText: String {
        let description: String? = if case .foreign(_, let text, _, _) = source { text } else { nil }
        guard let fraction else {
            if let description { return description }
            if case .foreign(let isDownloading, _, _, _) = source, !isDownloading { return loc("progress.status.writing") }
            return loc("progress.status.downloading")
        }
        let percentText = Self.percentText(fraction)
        guard let description else { return percentText }
        return loc("progress.status.withDescription \(percentText) \(description)")
    }

    /// The spoken Status column value: the percentage in words and the description.
    var spokenStatus: String {
        let description: String? = if case .foreign(_, let text, _, _) = source { text } else { nil }
        return [spokenState, description].compactMap { $0 }.joined(separator: ", ")
    }

    /// A fraction as a whole percentage in the UI language's format ("45%", „45 %“).
    static func percentText(_ fraction: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .percent
        formatter.maximumFractionDigits = 0
        formatter.roundingMode = .down
        formatter.locale = LocalizationOverride.formattingLocale
        return formatter.string(from: NSNumber(value: fraction)) ?? String(Int((fraction * 100).rounded(.down)))
    }
}
