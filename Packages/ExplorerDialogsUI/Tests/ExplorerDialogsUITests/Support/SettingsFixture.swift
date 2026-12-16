import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerStores
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
@testable import ExplorerDialogsUI

/// A Settings model over ``DialogFixture`` with recording system services, panels and hot key
/// probe; alerts are answered from a script and recorded.
@MainActor
final class SettingsFixture {
    let base: DialogFixture
    let system = RecordingSettingsSystemServices()
    let panels = RecordingSettingsPanels()
    let hotKeys = RecordingHotKeyProbe()
    let environment: SettingsEnvironment
    /// The alerts shown, in order.
    private(set) var alerts: [AlertContent] = []
    /// The answers (button identifiers), consumed in order; the escape answer when empty.
    var alertAnswers: [String] = []
    /// The announcements.
    private(set) var announcements: [String] = []
    private var lazyModel: SettingsModel?

    private init(base: DialogFixture) {
        self.base = base
        environment = SettingsEnvironment(system: system, panels: panels, hotKeys: hotKeys)
        environment.presentAlert = { [weak self] content in
            guard let self else { return AlertResult(buttonID: content.escapeID ?? "") }
            self.alerts.append(content)
            let answer = self.alertAnswers.isEmpty ? (content.escapeID ?? "") : self.alertAnswers.removeFirst()
            return AlertResult(buttonID: answer)
        }
        environment.announce = { [weak self] text in self?.announcements.append(text) }
    }

    static func make(settings: [String: SettingValue] = [:], managed: [String: SettingValue] = [:],
                     finder: [String: SettingValue] = [:],
                     configure: (TemporaryDirectory, FakeServices) throws -> Void = { _, _ in }) async throws -> SettingsFixture {
        SettingsFixture(base: try await DialogFixture.make(settings: settings, managed: managed, finder: finder, configure: configure))
    }

    var app: AppModel { base.app }
    var store: SettingsStore { app.stores.settings }

    /// The model (created on first use, after the test adjusted the environment).
    var model: SettingsModel {
        if let lazyModel { return lazyModel }
        let model = SettingsModel(app: app, environment: environment)
        lazyModel = model
        return model
    }

    /// A Settings window over the fixture that never goes on screen.
    func makeWindow() -> (SettingsWindowController, RecordingWindowPresenter) {
        let presenter = RecordingWindowPresenter()
        let controller = SettingsWindowController(app: app, environment: environment, dialogEnvironment: base.environment, host: base.host,
                                                  presenter: presenter)
        return (controller, presenter)
    }

    /// The stored (explicit) value of a key.
    func stored(_ key: String) -> SettingValue? { store.storedSettings.storedValue(forKey: key) }

    /// Sends a volume list to the model and waits until it arrived.
    func setVolumes(_ volumes: [VolumeRecord]) async throws {
        base.fakes.volumes.send(.volumesChanged(VolumeList(volumes: volumes)))
        try await eventuallyOnMain("volumes arrive") { self.app.volumes.volumes.count == volumes.count }
    }
}

/// Runs `body` with the forced language, synchronously (INSIGHTS: avoids sending errors).
@MainActor
func inLanguageSync<T>(_ language: String, _ body: () throws -> T) rethrows -> T {
    try LocalizationOverride.$language.withValue(language) { try body() }
}
