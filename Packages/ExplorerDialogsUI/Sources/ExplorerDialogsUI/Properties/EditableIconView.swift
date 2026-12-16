import AppKit
import ExplorerCore
import Foundation
import UniformTypeIdentifiers

/// The icon at the top of Properties ▸ General (DEV-026, PANE-140): a click selects it (focus
/// ring), ⌘V pastes an image from the pasteboard, an image or image file dropped on it becomes
/// the custom icon, ⌫ / ⌦ remove the custom icon, ⌘C copies the shown icon. The view only
/// reports the edits (``onSetIcon``, ``onRemoveIcon``); the Properties model writes them on OK or
/// Apply.
final class EditableIconView: NSImageView, NSUserInterfaceValidations {
    /// Called with PNG data of a pasted or dropped image.
    var onSetIcon: ((Data) -> Void)?
    /// Called for ⌫ / ⌦ on the selected icon.
    var onRemoveIcon: (() -> Void)?
    /// Called when a paste or drop has no usable image (the refusal message).
    var onRefuse: ((String) -> Void)?
    /// Whether the icon can be changed (the item exists, nothing is applying).
    var allowsIconChanges = true {
        didSet { updateAccessibility() }
    }
    /// The pasteboard of ⌘V and ⌘C (tests pass a private one).
    var pasteboard: NSPasteboard = .general
    /// The picture's own description and its name (A11Y-G122): VoiceOver reads "Photo,
    /// IMG_4211.HEIC, “Two people on a beach”" instead of "Icon".
    private(set) var imageDescription: (name: String, text: String)?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isEditable = false
        focusRingType = .exterior
        registerForDraggedTypes([.fileURL, .png, .tiff])
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityIdentifier("properties.icon")
        updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
    }

    /// Shows the description of the picture the icon shows (`nil`: the plain "Icon" label).
    func setImageDescription(_ text: String?, name: String) {
        imageDescription = text.map { (name, $0) }
        updateAccessibility()
    }

    private func updateAccessibility() {
        if let imageDescription {
            setAccessibleName(loc("properties.icon.described \(imageDescription.name) \(imageDescription.text)"))
        } else {
            setAccessibleName(loc("properties.icon.label"))
        }
        setAccessibilityHelp(allowsIconChanges ? loc("properties.icon.help") : nil)
    }

    // MARK: Keys and edit commands

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if flags.isEmpty, event.keyCode == 51 || event.keyCode == 117 {
            removeIcon()
            return
        }
        super.keyDown(with: event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        guard flags == .command else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v": paste(nil)
        case "c": copy(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }

    @objc func paste(_ sender: Any?) {
        guard allowsIconChanges else { return }
        guard let data = Self.iconData(from: pasteboard) else {
            onRefuse?(loc("properties.icon.noImage"))
            return
        }
        onSetIcon?(data)
    }

    @objc func copy(_ sender: Any?) {
        guard let image else { return }
        pasteboard.clearContents()
        pasteboard.writeObjects([image])
    }

    @objc func delete(_ sender: Any?) {
        removeIcon()
    }

    override func deleteBackward(_ sender: Any?) {
        removeIcon()
    }

    private func removeIcon() {
        guard allowsIconChanges else { return }
        onRemoveIcon?()
    }

    func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        switch item.action {
        case #selector(paste(_:)): allowsIconChanges && Self.iconData(from: pasteboard) != nil
        case #selector(copy(_:)): image != nil
        case #selector(delete(_:)): allowsIconChanges
        default: false
        }
    }

    // MARK: Drops

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard allowsIconChanges, Self.iconData(from: sender.draggingPasteboard) != nil else { return [] }
        return .copy
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        guard allowsIconChanges, let data = Self.iconData(from: sender.draggingPasteboard) else { return false }
        onSetIcon?(data)
        return true
    }

    // MARK: Images

    /// PNG data of the first image on a pasteboard: image data (PNG, TIFF, PDF) or an image file.
    static func iconData(from pasteboard: NSPasteboard) -> Data? {
        if let images = pasteboard.readObjects(forClasses: [NSImage.self], options: nil) as? [NSImage], let image = images.first,
           let data = IconPickerSheet.pngData(of: image) {
            return data
        }
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true,
                                                             .urlReadingContentsConformToTypes: [UTType.image.identifier]]
        guard let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], let url = urls.first,
              let image = NSImage(contentsOf: url) else { return nil }
        return IconPickerSheet.pngData(of: image)
    }
}
