import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerSystem

/// Screens that the test changes ("injected callbacks").
final class DeviceFakeScreens: ScreenProviding, DisplayChangeSource, @unchecked Sendable {
    private let lock = NSLock()
    private var current: [WindowPlacer.ScreenSnapshot]
    private var reads = 0
    private let hub = DeviceEventHub<DisplayChangeTrigger>()

    init(_ screens: [WindowPlacer.ScreenSnapshot]) {
        current = screens
    }

    func set(_ screens: [WindowPlacer.ScreenSnapshot]) { lock.withLock { current = screens } }
    var readCount: Int { lock.withLock { reads } }
    var subscriberCount: Int { hub.subscriberCount }

    func screens() async -> [WindowPlacer.ScreenSnapshot] {
        lock.withLock {
            reads += 1
            return current
        }
    }

    func triggers() -> AsyncStream<DisplayChangeTrigger> { hub.subscribe() }
    func fire(_ trigger: DisplayChangeTrigger) { hub.publish(trigger) }
}

/// TABS-G4: stable display arrangements after reconfiguration bursts.
@Suite(.timeLimit(.minutes(3)))
struct DisplayMonitorTests {
    static let builtIn = WindowPlacer.ScreenSnapshot(uuid: "BUILTIN", name: "Built-in Retina Display",
                                                     frame: WindowPlacer.Rect(x: 0, y: 0, width: 1512, height: 982),
                                                     visibleFrame: WindowPlacer.Rect(x: 0, y: 0, width: 1512, height: 944), isPrimary: true)
    static let external = WindowPlacer.ScreenSnapshot(uuid: "EXTERNAL", name: "Studio Display",
                                                      frame: WindowPlacer.Rect(x: 1512, y: 0, width: 2560, height: 1440))

    struct Harness {
        let screens = DeviceFakeScreens([DisplayMonitorTests.builtIn, DisplayMonitorTests.external])
        let clock = DeviceManualClock()
        let monitor: DisplayMonitor

        init() {
            monitor = DisplayMonitor(provider: screens, source: screens, clock: clock)
        }
    }

    @Test func startReadsTheArrangement() async throws {
        let harness = Harness()
        let screens = await harness.monitor.start()
        #expect(screens.map(\.uuid) == ["BUILTIN", "EXTERNAL"])
        #expect(await harness.monitor.screens == screens)
        #expect(await harness.monitor.signature == ConfigSignature(screens: screens))
        try await eventually { harness.screens.subscriberCount > 0 }
        _ = await harness.monitor.start()
        #expect(harness.screens.subscriberCount == 1, "a second start does not observe twice")
        await harness.monitor.stop()
        try await eventually { harness.screens.subscriberCount == 0 }
    }

    @Test func aBurstOfTenEventsTriggersExactlyOnePlacementPass() async throws {
        let harness = Harness()
        await harness.monitor.start()
        let events = DeviceStreamCollector(harness.monitor.events())
        try await eventually { harness.screens.subscriberCount > 0 }
        harness.screens.set([Self.builtIn])
        for index in 0..<10 {
            harness.screens.fire(index == 0 ? .reconfigurationBegan : .reconfigured)
            try await harness.clock.waitForSleepers()
            harness.clock.advance(by: .milliseconds(150))
        }
        try await Task.sleep(for: .milliseconds(30))
        #expect(!events.elements.contains { if case .didChange = $0 { true } else { false } }, "nothing before the burst is quiet")
        harness.clock.advance(by: .milliseconds(500))
        try await eventually { events.elements.contains { if case .didChange = $0 { true } else { false } } }
        try await Task.sleep(for: .milliseconds(50))
        let changes = events.elements.filter { if case .didChange = $0 { true } else { false } }
        #expect(changes.count == 1)
        #expect(changes.first == .didChange(old: [Self.builtIn, Self.external], new: [Self.builtIn]))
        let begins = events.elements.filter { if case .willChange = $0 { true } else { false } }
        #expect(begins == [.willChange([Self.builtIn, Self.external])], "the pre-change arrangement is captured once")
        #expect(await harness.monitor.screens == [Self.builtIn])
        await harness.monitor.stop()
    }

    @Test func anUnchangedArrangementPublishesNoPass() async throws {
        let harness = Harness()
        await harness.monitor.start()
        let events = DeviceStreamCollector(harness.monitor.events())
        await harness.monitor.handle(.appActivated)
        await harness.monitor.handle(.wake)
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: DisplayMonitor.debounce)
        try await eventually { harness.screens.readCount >= 2 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(events.elements.filter { if case .didChange = $0 { true } else { false } }.isEmpty)
        #expect(events.elements.count == 1, "only the burst start")
        await harness.monitor.handle(.screenParameters)
        #expect(events.elements.count <= 2)
        try await eventually { events.elements.count == 2 }
        await harness.monitor.stop()
    }

    @Test func aLateEventRestartsTheQuietPeriod() async throws {
        let harness = Harness()
        await harness.monitor.start()
        let events = DeviceStreamCollector(harness.monitor.events())
        await harness.monitor.handle(.reconfigured)
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .milliseconds(499))
        try await Task.sleep(for: .milliseconds(20))
        await harness.monitor.handle(.reconfigured)
        harness.screens.set([Self.external])
        try await harness.clock.waitForSleepers()
        harness.clock.advance(by: .milliseconds(500))
        try await eventually { events.elements.contains { if case .didChange = $0 { true } else { false } } }
        #expect(events.elements.filter { if case .didChange = $0 { true } else { false } }.count == 1)
        await harness.monitor.stop()
    }

    @Test func theRealSourceAndProviderWork() async {
        let screens = await SystemScreenProvider().screens()
        #expect(screens.filter(\.isPrimary).count <= 1)
        for screen in screens {
            #expect(screen.frame.size.width > 0)
            #expect(!screen.uuid.isEmpty)
        }
        let stream = SystemDisplayChangeSource().triggers()
        let task = Task { for await _ in stream {} }
        task.cancel()
        _ = await task.value
        #expect(DisplayChangeTrigger.allCases.count == 5)
    }
}
