import ExplorerCore
import Foundation
import IOKit.ps

/// The power and thermal state that decides whether background work may run (SRCH-105).
public struct PowerState: Sendable, Hashable {
    /// Low Power Mode is on.
    public var isLowPowerModeEnabled: Bool
    /// Running on battery power (not on AC).
    public var isOnBattery: Bool
    /// The battery charge 0…1, `nil` without a battery.
    public var batteryLevel: Double?
    /// The thermal state of the Mac.
    public var thermalState: ProcessInfo.ThermalState

    /// Creates a state; the defaults allow background work.
    public init(isLowPowerModeEnabled: Bool = false, isOnBattery: Bool = false, batteryLevel: Double? = nil, thermalState: ProcessInfo.ThermalState = .nominal) {
        self.isLowPowerModeEnabled = isLowPowerModeEnabled
        self.isOnBattery = isOnBattery
        self.batteryLevel = batteryLevel
        self.thermalState = thermalState
    }
}

/// The source of the power state (production: `ProcessInfo` and IOKit power sources).
public protocol PowerStateProviding: Sendable {
    func currentState() -> PowerState
}

/// The power state of this Mac.
public struct SystemPowerStateProvider: PowerStateProviding {
    /// Creates a provider.
    public init() {}

    /// Reads Low Power Mode, the thermal state and the power source (IOKit).
    public func currentState() -> PowerState {
        var state = PowerState(isLowPowerModeEnabled: ProcessInfo.processInfo.isLowPowerModeEnabled, thermalState: ProcessInfo.processInfo.thermalState)
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return state }
        if let providing = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? {
            state.isOnBattery = providing == kIOPMBatteryPowerKey
        }
        guard let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return state }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?.takeUnretainedValue() as? [String: Any],
                  (description[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int, let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0 else { continue }
            state.batteryLevel = Double(current) / Double(maximum)
        }
        return state
    }
}

/// Schedules MacExplorer's own background work — name index builds and catch-up, content
/// pre-extraction (SRCH-105). Work pauses while Low Power Mode is on, on battery below 20 %,
/// and while the thermal state is serious or critical, and resumes automatically. Spotlight's
/// scheduling is not affected.
public final class BackgroundWorkScheduler: Sendable {
    /// Why background work is paused.
    public enum PauseReason: String, Sendable, Hashable, CaseIterable {
        case lowPowerMode
        case lowBattery
        case thermalPressure
    }

    /// The battery level below which work pauses while on battery.
    public let minimumBatteryLevel: Double
    private let provider: any PowerStateProviding
    private let pollInterval: Duration

    /// - Parameters:
    ///   - provider: reads the power and thermal state.
    ///   - minimumBatteryLevel: on battery below this level work pauses.
    ///   - pollInterval: how often a paused wait re-checks the state.
    public init(provider: any PowerStateProviding = SystemPowerStateProvider(), minimumBatteryLevel: Double = 0.2, pollInterval: Duration = .seconds(30)) {
        self.provider = provider
        self.minimumBatteryLevel = minimumBatteryLevel
        self.pollInterval = pollInterval
    }

    /// The reason work is paused now, `nil` when it may run.
    public func pauseReason() -> PauseReason? {
        Self.pauseReason(for: provider.currentState(), minimumBatteryLevel: minimumBatteryLevel)
    }

    /// The pause rule (pure).
    public static func pauseReason(for state: PowerState, minimumBatteryLevel: Double = 0.2) -> PauseReason? {
        if state.isLowPowerModeEnabled { return .lowPowerMode }
        if state.thermalState == .serious || state.thermalState == .critical { return .thermalPressure }
        if state.isOnBattery, let level = state.batteryLevel, level < minimumBatteryLevel { return .lowBattery }
        return nil
    }

    /// Whether background work may run now.
    public var isAllowed: Bool { pauseReason() == nil }

    /// Waits until background work may run (re-checks the state every `pollInterval`).
    /// Throws `CancellationError` when the task is cancelled.
    public func waitUntilAllowed() async throws {
        while let reason = pauseReason() {
            Log.search.info("Background work paused: \(reason.rawValue, privacy: .public)")
            try await Task.sleep(for: pollInterval)
        }
        try Task.checkCancellation()
    }
}
