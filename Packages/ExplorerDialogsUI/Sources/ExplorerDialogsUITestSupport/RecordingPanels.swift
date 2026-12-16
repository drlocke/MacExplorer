import AppKit
import ExplorerCore
import ExplorerDialogsUI
import ExplorerModel
import Foundation

// Test-support API of ExplorerDialogsUI (this package's tests and the App's hosted tests): open,
// save and folder panels that answer from a script, and a hot-key probe that answers from a set.
// They live here, not in the production module, so no app build contains them (the binary gate of
// scripts/release-gates.sh fails on any test double in a production module).

/// Panels of the Settings window that answer from a script.
public final class RecordingSettingsPanels: SettingsPanelPresenting {
    /// What was asked, in order.
    public private(set) var requests: [String] = []
    /// The folder answers, consumed in order.
    public var folderAnswers: [[URL]] = []
    /// The application answers, consumed in order.
    public var applicationAnswers: [URL?] = []
    /// The sound answers, consumed in order.
    public var soundAnswers: [URL?] = []
    /// The import answers, consumed in order.
    public var settingsFileAnswers: [URL?] = []
    /// The export answers, consumed in order.
    public var exportAnswers: [URL?] = []

    /// Panels.
    public init() {}

    public func chooseFolders(allowsMultiple: Bool, prompt: String?) async -> [URL] {
        requests.append(allowsMultiple ? "folders" : "folder")
        return folderAnswers.isEmpty ? [] : folderAnswers.removeFirst()
    }

    public func chooseApplication() async -> URL? {
        requests.append("application")
        return applicationAnswers.isEmpty ? nil : applicationAnswers.removeFirst()
    }

    public func chooseSoundFile() async -> URL? {
        requests.append("sound")
        return soundAnswers.isEmpty ? nil : soundAnswers.removeFirst()
    }

    public func chooseSettingsFile() async -> URL? {
        requests.append("import")
        return settingsFileAnswers.isEmpty ? nil : settingsFileAnswers.removeFirst()
    }

    public func chooseExportDestination(suggestedName: String) async -> URL? {
        requests.append("export:\(suggestedName)")
        return exportAnswers.isEmpty ? nil : exportAnswers.removeFirst()
    }
}

/// A global hot-key probe that answers from a set (MENUS-G18).
public final class RecordingHotKeyProbe: GlobalHotKeyProbing {
    /// The chords other apps hold (`GlobalShortcut.chord` strings).
    public var takenChords: Set<String> = []
    /// The chords asked for, in order.
    public private(set) var probed: [String] = []

    /// A probe.
    public init() {}

    public func isTakenByAnotherApp(_ shortcut: AppSettings.GlobalShortcut) -> Bool {
        probed.append(shortcut.chord)
        return takenChords.contains(shortcut.chord)
    }
}

/// Open panels that answer from a script.
public final class RecordingOpenPanels: OpenPanelPresenting {
    /// The requests in order.
    public private(set) var requests: [OpenPanelPurpose] = []
    /// The answers, consumed in order (`nil` = cancelled).
    public var answers: [URL?] = []

    /// Panels.
    public init() {}

    public func chooseItem(for purpose: OpenPanelPurpose, prompt: String?, parent: NSWindow?) async -> URL? {
        requests.append(purpose)
        guard !answers.isEmpty else { return nil }
        return answers.removeFirst()
    }
}

/// A folder chooser that answers from a script.
public final class RecordingFolderChooser: FolderChoosing {
    /// The answers, consumed in order.
    public var answers: [URL?] = []
    /// The answers of ``chooseFolders(title:prompt:startingAt:parent:)``, consumed in order.
    public var multipleAnswers: [[URL]?] = []
    /// The prompts asked, in order.
    public private(set) var prompts: [String] = []

    /// A chooser.
    public init() {}

    public func chooseFolder(prompt: String, startingAt folder: URL?, parent: NSWindow?) async -> URL? {
        prompts.append(prompt)
        guard !answers.isEmpty else { return nil }
        return answers.removeFirst()
    }

    public func chooseFolders(title: String, prompt: String, startingAt folder: URL?, parent: NSWindow?) async -> [URL]? {
        prompts.append(prompt)
        guard !multipleAnswers.isEmpty else { return nil }
        return multipleAnswers.removeFirst()
    }
}

/// A Save Search panel that answers from a script.
public final class RecordingSaveSearchPanel: SaveSearchPanelPresenting {
    /// The requests in order.
    public private(set) var requests: [SaveSearchRequest] = []
    /// The answers, consumed in order.
    public var answers: [SaveSearchResult?] = []

    /// A presenter.
    public init() {}

    public func saveSearch(_ request: SaveSearchRequest, parent: NSWindow?) async -> SaveSearchResult? {
        requests.append(request)
        guard !answers.isEmpty else { return nil }
        return answers.removeFirst()
    }
}
