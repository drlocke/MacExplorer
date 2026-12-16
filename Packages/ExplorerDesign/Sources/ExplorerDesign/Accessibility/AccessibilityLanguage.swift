import AppKit
import ExplorerCore
import Foundation

/// The language VoiceOver speaks an element in (A11Y-G019).
///
/// Localized system names ("Schreibtisch" for Desktop) are words of the UI language; file names
/// keep the voice's own language. ``AXItemDescriptor/language`` decides it with Core's
/// `ItemSpeechFormatter.nameLanguage(of:)`; the views put it on the element
/// (`NSAccessibilityLanguageAttribute`, ``attribute``) and on the drawn name
/// (`NSAttributedString.Key.accessibilityLanguage`, ``attributed(_:language:)``). Without a
/// language nothing is set.
public nonisolated enum AccessibilityLanguage {
    /// `NSAccessibilityLanguageAttribute` (macOS 26): the BCP-47 language of a whole element.
    public static let attribute = NSAccessibility.Attribute(rawValue: "AXLanguage")

    /// `text` with the language over its whole length; `text` unchanged without a language.
    public static func attributed(_ text: NSAttributedString, language: String?) -> NSAttributedString {
        guard let language, text.length > 0 else { return text }
        let result = NSMutableAttributedString(attributedString: text)
        result.addAttribute(.accessibilityLanguage, value: language, range: NSRange(location: 0, length: result.length))
        return result
    }

    /// `text` with the language over its whole length; plain without a language.
    public static func attributed(_ text: String, language: String?, attributes: [NSAttributedString.Key: Any] = [:]) -> NSAttributedString {
        attributed(NSAttributedString(string: text, attributes: attributes), language: language)
    }

    /// The language attribute at the start of `text`, `nil` when none is set.
    public static func language(of text: NSAttributedString) -> String? {
        guard text.length > 0 else { return nil }
        return text.attribute(.accessibilityLanguage, at: 0, effectiveRange: nil) as? String
    }
}

/// A view that tells VoiceOver the language of its label (A11Y-G019); ``AXItemDescriptor``
/// sets it with the label.
@MainActor
public protocol AccessibilityLanguageProviding: AnyObject {
    /// The BCP-47 language of the label, `nil` for the voice's own language.
    var accessibilityLanguageCode: String? { get set }
}
