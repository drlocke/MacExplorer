import AppKit
import Carbon.HIToolbox
import ExplorerCore
import ExplorerStores
import Foundation
import UniformTypeIdentifiers

/// The open and save panels of the Settings window and the sheets it opens. The controllers
/// never create `NSOpenPanel`/`NSSavePanel` themselves, so they run off-screen in tests with
/// the recording panels of ExplorerDialogsUITestSupport.
@MainActor
public protocol SettingsPanelPresenting: AnyObject {
    /// Chooses folders (`allowsMultiple` for the Gallery collection, PANE-059); empty = cancelled.
    func chooseFolders(allowsMultiple: Bool, prompt: String?) async -> [URL]
    /// Chooses an application (Choose App…, Other…); `nil` = cancelled.
    func chooseApplication() async -> URL?
    /// Chooses a sound file (the click sound's Other…, NAV-G030); `nil` = cancelled.
    func chooseSoundFile() async -> URL?
    /// Chooses a `.mexsettings` file to import (MAC-G075); `nil` = cancelled.
    func chooseSettingsFile() async -> URL?
    /// Chooses where an export goes (MAC-G075); `nil` = cancelled.
    func chooseExportDestination(suggestedName: String) async -> URL?
}

/// The production panels, shown as sheets on ``parentWindow``.
public final class SystemSettingsPanels: SettingsPanelPresenting {
    /// The window the panels attach to (the Settings window); app-modal without one.
    public var parentWindow: () -> NSWindow? = { nil }

    /// Panels.
    public init() {}

    private func run(_ panel: NSSavePanel) async -> Bool {
        let response: NSApplication.ModalResponse
        if let parent = parentWindow(), parent.isVisible {
            response = await panel.beginSheetModal(for: parent)
        } else {
            response = panel.runModal()
        }
        return response == .OK
    }

    public func chooseFolders(allowsMultiple: Bool, prompt: String?) async -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = allowsMultiple
        panel.resolvesAliases = true
        if let prompt { panel.prompt = prompt }
        return await run(panel) ? panel.urls : []
    }

    public func chooseApplication() async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(filePath: "/Applications", directoryHint: .isDirectory)
        panel.treatsFilePackagesAsDirectories = false
        return await run(panel) ? panel.url : nil
    }

    public func chooseSoundFile() async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.audio]
        return await run(panel) ? panel.url : nil
    }

    public func chooseSettingsFile() async -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [UTType(exportedAs: SettingsTransfer.typeIdentifier, conformingTo: .json), .json]
        return await run(panel) ? panel.url : nil
    }

    public func chooseExportDestination(suggestedName: String) async -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = suggestedName
        panel.allowedContentTypes = [UTType(exportedAs: SettingsTransfer.typeIdentifier, conformingTo: .json)]
        panel.canCreateDirectories = true
        return await run(panel) ? panel.url : nil
    }
}

// MARK: - Global hot keys (MENUS-G18)

/// Tells whether another app holds a system-wide shortcut exclusively ("Taken by another app").
@MainActor
public protocol GlobalHotKeyProbing: AnyObject {
    /// Whether `shortcut` is registered exclusively by another app.
    func isTakenByAnotherApp(_ shortcut: AppSettings.GlobalShortcut) -> Bool
}

/// The Carbon probe: registers the chord exclusively for a moment. `eventHotKeyExistsErr` means
/// another process holds it; the probe unregisters its own registration at once.
public final class CarbonHotKeyProbe: GlobalHotKeyProbing {
    /// A probe.
    public init() {}

    public func isTakenByAnotherApp(_ shortcut: AppSettings.GlobalShortcut) -> Bool {
        var reference: EventHotKeyRef?
        let identifier = EventHotKeyID(signature: OSType(0x4D58_5052), id: 1) // 'MXPR'
        let status = RegisterEventHotKey(UInt32(shortcut.keyCode), Self.carbonModifiers(shortcut.modifiers), identifier,
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &reference)
        if let reference { UnregisterEventHotKey(reference) }
        return status == OSStatus(eventHotKeyExistsErr)
    }

    /// The Carbon modifier mask of a shortcut.
    static func carbonModifiers(_ modifiers: Set<AppSettings.GlobalShortcut.Modifier>) -> UInt32 {
        var mask: UInt32 = 0
        if modifiers.contains(.command) { mask |= UInt32(cmdKey) }
        if modifiers.contains(.shift) { mask |= UInt32(shiftKey) }
        if modifiers.contains(.option) { mask |= UInt32(optionKey) }
        if modifiers.contains(.control) { mask |= UInt32(controlKey) }
        return mask
    }
}
