import AudioToolbox
import ExplorerCore
import Foundation
import Synchronization

/// The sound of `general.sounds.navigationClickSound` (NAV-G030): the original click shipped
/// with the app, a system alert sound of `/System/Library/Sounds`, or a custom file.
public enum NavigationClickSound: Sendable, Hashable {
    /// MacExplorer's own click (synthesized, see ``ClickSoundSynthesizer``).
    case click
    /// A system alert sound by name ("Tink", "Pop").
    case system(String)
    /// A custom sound file chosen with Other….
    case file(URL)

    /// The setting value "click"; `click` by default.
    public static let settingDefault = "click"

    /// Parses the setting value: "click", a system sound name, or an absolute path.
    public init(settingValue: String) {
        if settingValue.isEmpty || settingValue == Self.settingDefault {
            self = .click
        } else if settingValue.hasPrefix("/") {
            self = .file(URL(fileURLWithPath: settingValue))
        } else if settingValue.hasPrefix("file://"), let url = URL(string: settingValue) {
            self = .file(url)
        } else {
            self = .system(settingValue)
        }
    }

    /// The setting value of this sound.
    public var settingValue: String {
        switch self {
        case .click: Self.settingDefault
        case .system(let name): name
        case .file(let url): url.path
        }
    }
}

/// The two Finder sounds of the Trash (OPS-050, OPS-082, DEV-100).
public enum TrashSound: String, Sendable, Hashable, CaseIterable {
    case moveToTrash
    case emptyTrash

    /// The system sound file.
    public var fileURL: URL {
        let base = "/System/Library/Components/CoreAudio.component/Contents/SharedSupport/SystemSounds/finder/"
        return URL(fileURLWithPath: base + (self == .moveToTrash ? "move to trash.aif" : "empty trash.aif"))
    }
}

/// Plays a sound file as a user-interface sound.
public protocol UISoundOutput: Sendable {
    /// Plays the file with `kAudioServicesPropertyIsUISound = 1` (silent when the user turned
    /// "Play user interface sound effects" off); `false` when the file cannot be played.
    @discardableResult
    func playUISound(at url: URL) -> Bool
}

/// The production output on System Sound Services. Sound IDs are created once per file and
/// kept for the session.
public final class SystemUISoundOutput: UISoundOutput {
    private let soundIDs = Mutex<[String: SystemSoundID]>([:])

    public init() {}

    @discardableResult
    public func playUISound(at url: URL) -> Bool {
        let key = url.standardizedFileURL.path
        let soundID: SystemSoundID? = soundIDs.withLock { cache in
            if let existing = cache[key] { return existing }
            var created: SystemSoundID = 0
            guard AudioServicesCreateSystemSoundID(url as CFURL, &created) == noErr else { return nil }
            var isUISound: UInt32 = 1
            AudioServicesSetProperty(kAudioServicesPropertyIsUISound, UInt32(MemoryLayout<SystemSoundID>.size), &created,
                                     UInt32(MemoryLayout<UInt32>.size), &isUISound)
            cache[key] = created
            return created
        }
        guard let soundID else {
            Log.system.error("Sound \(url.lastPathComponent, privacy: .public) could not be loaded")
            return false
        }
        AudioServicesPlaySystemSound(soundID)
        return true
    }

    deinit {
        for soundID in soundIDs.withLock({ Array($0.values) }) {
            AudioServicesDisposeSystemSoundID(soundID)
        }
    }
}

/// Plays MacExplorer's interface sounds: the optional navigation click (NAV-G030) and the
/// Trash sounds (OPS-050, OPS-082).
///
/// The caller decides which navigations are user-started (TabModel); this player applies the
/// setting, the system switch and the 100 ms rate limit, so holding ⌘[ does not rattle.
public final class UISoundPlayer: Sendable {
    /// The minimum time between two navigation clicks.
    public static let navigationClickInterval: Duration = .milliseconds(100)

    /// The folder of the system alert sounds.
    public static let systemSoundsFolder = URL(fileURLWithPath: "/System/Library/Sounds", isDirectory: true)

    private let output: any UISoundOutput
    private let preferences: any SystemPreferencesStore
    private let clickFileProvider: @Sendable () -> URL?
    private let now: @Sendable () -> ContinuousClock.Instant
    private let lastClick = Mutex<ContinuousClock.Instant?>(nil)
    private let systemSoundsFolder: URL

    /// - Parameters:
    ///   - output: plays sound files (tests inject a spy).
    ///   - preferences: reads the system's "Play user interface sound effects" switch.
    ///   - clickFile: returns the file of MacExplorer's own click (default: synthesized once
    ///     into the caches folder).
    ///   - now: the clock of the rate limit.
    ///   - systemSoundsFolder: where system alert sounds are looked up.
    public init(
        output: any UISoundOutput = SystemUISoundOutput(),
        preferences: any SystemPreferencesStore = CFPreferencesStore(),
        clickFile: (@Sendable () -> URL?)? = nil,
        now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now },
        systemSoundsFolder: URL = UISoundPlayer.systemSoundsFolder
    ) {
        self.output = output
        self.preferences = preferences
        self.clickFileProvider = clickFile ?? { ClickSoundSynthesizer.cachedClickFile() }
        self.now = now
        self.systemSoundsFolder = systemSoundsFolder
    }

    /// Whether "Play user interface sound effects" is on (`com.apple.sound.uiaudio.enabled`,
    /// unset = on). With it off, Settings shows ``uiSoundEffectsOffNote`` and a button that
    /// opens Sound settings.
    public var isUISoundEffectsEnabled: Bool {
        let domains: [PreferenceDomain] = [.systemSound, .global, PreferenceDomain(applicationID: nil, isAnyHost: false)]
        for domain in domains {
            if let value = PreferenceValue.bool(preferences.value(forKey: "com.apple.sound.uiaudio.enabled", in: domain)) {
                return value
            }
        }
        return true
    }

    /// "Turn on “Play user interface sound effects” in Sound settings to hear the click."
    public static var uiSoundEffectsOffNote: String { loc("sound.uiEffectsOff.note") }

    /// Plays the navigation click when `enabled` (`general.sounds.navigationClick`) and the last
    /// click is at least 100 ms ago. Returns whether a sound was played.
    @discardableResult
    public func playNavigationClick(enabled: Bool, sound: NavigationClickSound) -> Bool {
        guard enabled else { return false }
        let current = now()
        let allowed = lastClick.withLock { last -> Bool in
            if let last, last.duration(to: current) < Self.navigationClickInterval { return false }
            last = current
            return true
        }
        guard allowed, let url = fileURL(for: sound) else { return false }
        return output.playUISound(at: url)
    }

    /// Plays a Trash sound when `enabled` (`general.sounds.trash`); once per operation.
    @discardableResult
    public func playTrashSound(_ sound: TrashSound, enabled: Bool) -> Bool {
        guard enabled else { return false }
        return output.playUISound(at: sound.fileURL)
    }

    /// The file of a navigation sound, `nil` when it does not exist.
    public func fileURL(for sound: NavigationClickSound) -> URL? {
        switch sound {
        case .click:
            return clickFileProvider()
        case .system(let name):
            return systemSounds().first { $0.deletingPathExtension().lastPathComponent == name }
        case .file(let url):
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    /// The system alert sounds for the Sound pop-up, sorted by name.
    public func systemSounds() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: systemSoundsFolder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { ["aiff", "aif", "caf", "wav"].contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// The localized title of a sound for the pop-up ("Click" / „Klick“, system names as is).
    public static func title(of sound: NavigationClickSound) -> String {
        switch sound {
        case .click: loc("sound.click.title")
        case .system(let name): name
        case .file(let url): url.deletingPathExtension().lastPathComponent
        }
    }
}

/// MacExplorer's original navigation click: a 12 ms decaying 2.4 kHz tone with a soft attack,
/// synthesized as 16-bit mono PCM WAV (no binary asset in the repository).
public enum ClickSoundSynthesizer {
    public static let sampleRate = 44_100

    /// The WAV file data of the click.
    public static func clickWAVData() -> Data {
        let sampleCount = sampleRate * 12 / 1000
        var samples = [Int16](repeating: 0, count: sampleCount)
        for index in 0..<sampleCount {
            let time = Double(index) / Double(sampleRate)
            let attack = min(1, Double(index) / 22)
            let envelope = attack * exp(-time * 420)
            let value = sin(2 * .pi * 2_400 * time) * envelope * 0.55
            samples[index] = Int16(max(-1, min(1, value)) * Double(Int16.max))
        }
        return wavData(samples: samples, sampleRate: sampleRate)
    }

    /// Wraps 16-bit mono samples in a RIFF/WAVE container.
    static func wavData(samples: [Int16], sampleRate: Int) -> Data {
        var data = Data()
        func append<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
        }
        let payload = samples.count * 2
        data.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36 + payload))
        data.append(contentsOf: Array("WAVE".utf8))
        data.append(contentsOf: Array("fmt ".utf8)); append(UInt32(16)); append(UInt16(1)); append(UInt16(1))
        append(UInt32(sampleRate)); append(UInt32(sampleRate * 2)); append(UInt16(2)); append(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); append(UInt32(payload))
        for sample in samples { append(sample) }
        return data
    }

    /// Writes the click once into `directory` (default: the app's caches folder) and returns it.
    public static func cachedClickFile(in directory: URL? = nil) -> URL? {
        let folder = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("de.macexplorer.MacExplorer/Sounds", isDirectory: true)
        guard let folder else { return nil }
        let file = folder.appendingPathComponent("NavigationClick.wav")
        if FileManager.default.fileExists(atPath: file.path) { return file }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try clickWAVData().write(to: file, options: .atomic)
            return file
        } catch {
            Log.error(ExplorerError(error, url: file), category: .system, context: "Writing the click sound failed")
            return nil
        }
    }
}
