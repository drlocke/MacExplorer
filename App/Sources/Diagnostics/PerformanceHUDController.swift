import AppKit
import ExplorerCore
import ExplorerModel
import Foundation

/// The values of the performance HUD (VIEWS-G285).
struct PerformanceSample: Hashable {
    /// The process's physical footprint in bytes.
    var footprint: Int64
    /// The estimated bytes of the live folder models.
    var modelBytes: Int
    /// The folder model budget.
    var modelBudget: Int
    /// The number of live folder models.
    var modelCount: Int
    /// The items in the live folder models.
    var itemCount: Int
    /// The bytes of decoded thumbnails in memory.
    var thumbnailBytes: Int64
    /// The running file operations.
    var runningJobs: Int
    /// The open windows and tabs.
    var windows: Int
    var tabs: Int

    /// The HUD lines.
    var lines: [String] {
        let bytes = ByteCountFormatter()
        bytes.countStyle = .memory
        return [
            loc("hud.footprint \(bytes.string(fromByteCount: footprint))"),
            loc("hud.models \(String(modelCount)) \(bytes.string(fromByteCount: Int64(modelBytes))) \(bytes.string(fromByteCount: Int64(modelBudget)))"),
            loc("hud.items \(String(itemCount))"),
            loc("hud.thumbnails \(bytes.string(fromByteCount: thumbnailBytes))"),
            loc("hud.jobs \(String(runningJobs))"),
            loc("hud.windows \(String(windows)) \(String(tabs))"),
        ]
    }
}

/// Debug ▸ Performance HUD (VIEWS-G285): a small floating panel in the top-right corner of the
/// main screen that shows the footprint, the live folder models (count, estimated bytes against
/// the budget, items), the thumbnail memory, the running operations and the windows and tabs,
/// refreshed every second. It never takes the focus.
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class PerformanceHUDController {
    private weak var environment: AppEnvironment?
    private let panel: NSPanel
    private let label = NSTextField(labelWithString: "")
    private var timer: Timer?
    /// The values shown last.
    private(set) var sample: PerformanceSample?

    /// A HUD over an environment.
    init(environment: AppEnvironment) {
        self.environment = environment
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 280, height: 120), styleMask: [.hudWindow, .titled, .utilityWindow, .nonactivatingPanel],
                        backing: .buffered, defer: true)
        panel.title = loc("hud.title")
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        label.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        label.maximumNumberOfLines = 0
        label.translatesAutoresizingMaskIntoConstraints = false
        label.setAccessibilityLabel(loc("hud.title"))
        panel.contentView?.addSubview(label)
        if let content = panel.contentView {
            NSLayoutConstraint.activate([
                label.topAnchor.constraint(equalTo: content.topAnchor, constant: 10),
                label.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 12),
                label.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -12),
                label.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -10),
            ])
        }
    }

    isolated deinit {
        timer?.invalidate()
    }

    /// Whether the HUD is shown.
    private(set) var isVisible = false

    /// Shows the HUD (`onScreen: false` samples without ordering the panel front, tests).
    func show(onScreen: Bool = true) {
        isVisible = true
        refresh()
        if onScreen {
            if let screen = NSScreen.main?.visibleFrame {
                panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 20, y: screen.maxY - 20))
            }
            panel.orderFrontRegardless()
        }
        timer?.invalidate()
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// Hides the HUD.
    func hide() {
        isVisible = false
        timer?.invalidate()
        timer = nil
        panel.orderOut(nil)
    }

    /// Takes a sample and shows it.
    func refresh() {
        guard let environment else { return }
        let sample = Self.sample(of: environment)
        self.sample = sample
        label.stringValue = sample.lines.joined(separator: "\n")
    }

    /// The current values of an environment.
    static func sample(of environment: AppEnvironment) -> PerformanceSample {
        let app = environment.app
        let models = app.directoryModels.models
        return PerformanceSample(
            footprint: footprint(), modelBytes: app.directoryModels.usedBytes, modelBudget: app.directoryModels.budget, modelCount: models.count,
            itemCount: models.reduce(0) { $0 + $1.table.count }, thumbnailBytes: Int64(environment.thumbnailService.cacheUsage.bytes),
            runningJobs: app.operations.activeJobs.count, windows: app.windows.count, tabs: app.allTabs.count
        )
    }

    /// The physical footprint of the process (`task_vm_info.phys_footprint`).
    static func footprint() -> Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}
