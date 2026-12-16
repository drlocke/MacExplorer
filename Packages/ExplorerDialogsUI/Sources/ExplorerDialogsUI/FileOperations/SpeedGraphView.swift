import AppKit
import Charts
import ExplorerCore
import Foundation
import SwiftUI

/// The data of the speed graph of More details (OPS-042): x = percent complete (not time),
/// y = throughput, with a horizontal line at the current speed.
public nonisolated struct SpeedGraphData: Hashable, Sendable {
    /// The samples (percent → bytes per second).
    public var samples: [OperationProgress.SpeedSample]
    /// The current speed.
    public var currentSpeed: Double?
    /// "Speed: 12.3 MB/s".
    public var speedText: String?

    /// Graph data.
    public init(samples: [OperationProgress.SpeedSample], currentSpeed: Double?, speedText: String?) {
        self.samples = samples
        self.currentSpeed = currentSpeed
        self.speedText = speedText
    }

    /// The y-axis maximum: the highest sample or speed plus 10 % headroom (never 0).
    public var maximumSpeed: Double {
        let peak = max(samples.map(\.bytesPerSecond).max() ?? 0, currentSpeed ?? 0)
        return peak > 0 ? peak * 1.1 : 1
    }
}

/// The speed graph: Swift Charts area and line marks over percent complete, accent colour at
/// 30 % fill, a rule mark at the current speed with the "Speed: …" label. Decorative axes are
/// hidden (Windows shows none); VoiceOver reads the speed text.
public struct SpeedGraphChart: View {
    /// The data.
    public var data: SpeedGraphData

    /// A chart.
    public init(data: SpeedGraphData) {
        self.data = data
    }

    private struct Point: Identifiable {
        var id: Int
        var percent: Double
        var speed: Double
    }

    public var body: some View {
        let points = data.samples.enumerated().map { Point(id: $0.offset, percent: $0.element.percentComplete, speed: $0.element.bytesPerSecond) }
        Chart {
            ForEach(points) { point in
                AreaMark(x: .value("percent", point.percent), y: .value("speed", point.speed))
                    .foregroundStyle(Color.accentColor.opacity(0.3))
                LineMark(x: .value("percent", point.percent), y: .value("speed", point.speed))
                    .foregroundStyle(Color.accentColor)
            }
            if let speed = data.currentSpeed, speed > 0 {
                RuleMark(y: .value("current", speed))
                    .foregroundStyle(Color.primary.opacity(0.6))
                    .annotation(position: .top, alignment: .trailing) {
                        if let text = data.speedText {
                            Text(verbatim: text)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
            }
        }
        .chartXScale(domain: 0 ... 100)
        .chartYScale(domain: 0 ... data.maximumSpeed)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: loc("accessibility.fileOperations.speedGraph")))
        .accessibilityValue(Text(verbatim: data.speedText ?? ""))
    }
}

/// The AppKit host of the speed graph inside a job row.
public final class SpeedGraphView: NSView {
    /// The height of the graph.
    public static let height: CGFloat = 72
    private let hosting: NSHostingView<SpeedGraphChart>
    /// The data shown.
    public private(set) var data: SpeedGraphData

    /// A graph for `data`.
    public init(data: SpeedGraphData) {
        self.data = data
        hosting = NSHostingView(rootView: SpeedGraphChart(data: data))
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: Self.height))
        hosting.translatesAutoresizingMaskIntoConstraints = false
        addSubview(hosting)
        translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            hosting.leadingAnchor.constraint(equalTo: leadingAnchor),
            hosting.trailingAnchor.constraint(equalTo: trailingAnchor),
            hosting.topAnchor.constraint(equalTo: topAnchor),
            hosting.bottomAnchor.constraint(equalTo: bottomAnchor),
            heightAnchor.constraint(equalToConstant: Self.height),
        ])
        wantsLayer = true
        layer?.cornerRadius = 4
        layer?.borderWidth = 1
        updateBorder()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows new data.
    public func update(_ data: SpeedGraphData) {
        guard data != self.data else { return }
        self.data = data
        hosting.rootView = SpeedGraphChart(data: data)
    }

    public override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorder()
    }

    private func updateBorder() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.borderColor = NSColor.separatorColor.cgColor
        }
    }
}
