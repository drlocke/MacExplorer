import AppKit
import Carbon.HIToolbox
import ExplorerCore
import ExplorerModel
import Foundation

/// The result of registering a system-wide hot key.
enum HotKeyRegistrationResult: Hashable {
    /// The hot key is registered.
    case registered
    /// Another app registered the chord exclusively (`eventHotKeyExistsErr`, MENUS-G18).
    case takenByAnotherApp
    /// Registration failed with a Carbon status.
    case failed(OSStatus)
}

/// Registers system-wide hot keys by physical key code (tests inject a fake).
protocol HotKeyRegistering: AnyObject {
    /// Registers `keyCode` + Carbon `modifiers` under `id`.
    func register(keyCode: UInt32, modifiers: UInt32, id: UInt32) -> HotKeyRegistrationResult
    /// Unregisters the hot key `id`.
    func unregister(id: UInt32)
    /// Called with the `id` of a pressed hot key.
    var onPress: ((UInt32) -> Void)? { get set }
}

/// Carbon `RegisterEventHotKey` (MENUS-G18): needs no Accessibility or Input Monitoring
/// permission and registers exclusively (`kEventHotKeyExclusive`), so a chord another app owns
/// is reported instead of stolen.
@MainActor // explicit: the isolated deinit needs it in optimized (whole-module) builds
final class CarbonHotKeyRegistrar: HotKeyRegistering {
    /// The signature of MacExplorer's hot keys ('MXhk').
    nonisolated static let signature: OSType = 0x4D58_686B
    /// The notification the Carbon handler posts (its `object` is the hot key id as NSNumber).
    nonisolated static let pressedNotification = Notification.Name("de.macexplorer.hotKeyPressed")

    private var references: [UInt32: EventHotKeyRef] = [:]
    private var handler: EventHandlerRef?
    private var observer: (any NSObjectProtocol)?
    var onPress: ((UInt32) -> Void)?

    init() {}

    isolated deinit {
        for reference in references.values { UnregisterEventHotKey(reference) }
        if let handler { RemoveEventHandler(handler) }
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    func register(keyCode: UInt32, modifiers: UInt32, id: UInt32) -> HotKeyRegistrationResult {
        installHandlerIfNeeded()
        unregister(id: id)
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(keyCode, modifiers, EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(),
                                         OptionBits(kEventHotKeyExclusive), &reference)
        switch status {
        case noErr:
            if let reference { references[id] = reference }
            return .registered
        case OSStatus(eventHotKeyExistsErr):
            return .takenByAnotherApp
        default:
            return .failed(status)
        }
    }

    func unregister(id: UInt32) {
        guard let reference = references.removeValue(forKey: id) else { return }
        UnregisterEventHotKey(reference)
    }

    private func installHandlerIfNeeded() {
        guard handler == nil else { return }
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        var reference: EventHandlerRef?
        let status = InstallEventHandler(GetApplicationEventTarget(), Self.makeHandler(), 1, &spec, nil, &reference)
        if status == noErr { handler = reference } else { Log.app.error("InstallEventHandler failed with \(status, privacy: .public)") }
        observer = NotificationCenter.default.addObserver(forName: Self.pressedNotification, object: nil, queue: .main) { [weak self] note in
            guard let id = (note.object as? NSNumber)?.uint32Value else { return }
            MainActor.assumeIsolated { self?.onPress?(id) }
        }
    }

    /// The Carbon handler, built outside the main actor: it reads the hot key id and posts it.
    private nonisolated static func makeHandler() -> EventHandlerUPP {
        { _, event, _ -> OSStatus in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var hotKey = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &hotKey)
            guard status == noErr, hotKey.signature == CarbonHotKeyRegistrar.signature else { return OSStatus(eventNotHandledErr) }
            NotificationCenter.default.post(name: CarbonHotKeyRegistrar.pressedNotification, object: NSNumber(value: hotKey.id))
            return noErr
        }
    }
}

/// The global shortcuts of MacExplorer (TAB-031, MENUS-G18, SRCH-093): "Open MacExplorer from
/// anywhere" (`general.globalShortcut.openWindow`, default ⌥⌘E, D-05) performs
/// `app.globalNewWindow`; "Search in MacExplorer from anywhere" (`general.globalShortcut.search`,
/// unassigned by default) performs `app.globalSearch`.
///
/// Shortcuts are registered by their stored physical key code, so the key labelled E triggers it
/// on every layout. They are re-registered when the settings change; a chord another app owns
/// keeps the previous registration active and is reported through ``status``. Everything is
/// unregistered by ``stop()`` (quit, uninstall).
final class GlobalHotKeyController {
    /// The two global shortcuts.
    enum Purpose: UInt32, CaseIterable, Hashable {
        /// `app.globalNewWindow`.
        case openWindow = 1
        /// `app.globalSearch`.
        case search = 2

        /// The command performed.
        var command: CommandID { self == .openWindow ? .appGlobalNewWindow : .appGlobalSearch }

        /// The settings key.
        var key: SettingKey<AppSettings.GlobalShortcut?> {
            self == .openWindow ? AppSettings.Keys.generalGlobalShortcutOpenWindow : AppSettings.Keys.generalGlobalShortcutSearch
        }
    }

    /// The registration state of a shortcut.
    enum Status: Hashable {
        /// Not assigned (or cleared).
        case unassigned
        /// Registered with this chord.
        case active(AppSettings.GlobalShortcut)
        /// The chord is taken by another app; `previous` stays active.
        case conflict(requested: AppSettings.GlobalShortcut, previous: AppSettings.GlobalShortcut?)
        /// The chord is not a valid global shortcut or Carbon refused it.
        case invalid(AppSettings.GlobalShortcut)
    }

    private weak var app: AppModel?
    private let registrar: any HotKeyRegistering
    private var settingsToken: ObserverToken?
    /// The chords registered now.
    private(set) var registered: [Purpose: AppSettings.GlobalShortcut] = [:]
    /// The state of each shortcut (Settings ▸ General reads it).
    private(set) var status: [Purpose: Status] = [:]
    /// Called after a hot key performed its command (tests).
    var onPerform: ((CommandID) -> Void)?

    /// A controller registering through `registrar`.
    init(app: AppModel, registrar: any HotKeyRegistering) {
        self.app = app
        self.registrar = registrar
        registrar.onPress = { [weak self] id in self?.pressed(id) }
    }

    private var currentSettings: AppSettings? { app?.settings }

    /// Registers the configured shortcuts and follows the settings.
    func start() {
        apply()
        settingsToken = app?.observeSettings([AppSettings.Keys.generalGlobalShortcutOpenWindow.name, AppSettings.Keys.generalGlobalShortcutSearch.name]) { [weak self] in
            self?.apply()
        }
    }

    /// Unregisters every shortcut (quit, uninstall).
    func stop() {
        settingsToken?.cancel()
        settingsToken = nil
        for purpose in registered.keys { registrar.unregister(id: purpose.rawValue) }
        registered.removeAll()
        status.removeAll()
    }

    /// Registers the shortcuts of the current settings.
    func apply() {
        guard let settings = currentSettings else { return }
        for purpose in Purpose.allCases {
            update(purpose, to: settings[purpose.key])
        }
    }

    private func update(_ purpose: Purpose, to shortcut: AppSettings.GlobalShortcut?) {
        let previous = registered[purpose]
        guard shortcut != previous || status[purpose] == nil else { return }
        guard let shortcut else {
            if previous != nil { registrar.unregister(id: purpose.rawValue) }
            registered[purpose] = nil
            status[purpose] = .unassigned
            return
        }
        guard shortcut.isValidGlobalShortcut, let code = UInt32(exactly: shortcut.keyCode) else {
            status[purpose] = .invalid(shortcut)
            return
        }
        switch registrar.register(keyCode: code, modifiers: shortcut.chordModifiers.carbonModifiers, id: purpose.rawValue) {
        case .registered:
            registered[purpose] = shortcut
            status[purpose] = .active(shortcut)
        case .takenByAnotherApp:
            Log.app.notice("Global shortcut \(shortcut.displayString, privacy: .public) is taken by another app")
            if let previous, let previousCode = UInt32(exactly: previous.keyCode),
               registrar.register(keyCode: previousCode, modifiers: previous.chordModifiers.carbonModifiers, id: purpose.rawValue) == .registered {
                registered[purpose] = previous
            } else {
                registered[purpose] = nil
            }
            status[purpose] = .conflict(requested: shortcut, previous: registered[purpose])
        case .failed(let code):
            Log.app.error("Registering the global shortcut failed with \(code, privacy: .public)")
            registered[purpose] = nil
            status[purpose] = .invalid(shortcut)
        }
    }

    /// Whether a chord could be registered now (the recorder asks before storing it, MENUS-G18).
    func canRegister(_ shortcut: AppSettings.GlobalShortcut) -> Bool {
        guard shortcut.isValidGlobalShortcut, let code = UInt32(exactly: shortcut.keyCode) else { return false }
        if registered.values.contains(shortcut) { return true }
        let probe: UInt32 = 99
        let result = registrar.register(keyCode: code, modifiers: shortcut.chordModifiers.carbonModifiers, id: probe)
        registrar.unregister(id: probe)
        return result == .registered
    }

    /// A hot key was pressed: the command runs in the key window's context.
    func pressed(_ id: UInt32) {
        guard let purpose = Purpose(rawValue: id) else { return }
        guard let app else { return }
        let dispatcher = app.dispatcher
        let command = purpose.command
        Task {
            await dispatcher.perform(command, surface: .keyboard)
            self.onPerform?(command)
        }
    }
}
