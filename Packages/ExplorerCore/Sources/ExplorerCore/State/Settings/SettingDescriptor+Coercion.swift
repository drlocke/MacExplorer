import Foundation

extension SettingDescriptor {
    /// Converts a managed value or a launch argument (`-view.showHiddenItems YES`, Appendix B
    /// §B.5.5) into a validated setting value.
    ///
    /// The argument domain delivers most values as strings, so strings are coerced to the
    /// descriptor's type: Booleans from `YES`/`NO`/`true`/`false`/`1`/`0`, numbers from decimal
    /// strings, lists and objects from JSON text. Returns `nil` when the value cannot be used.
    public func value(fromPropertyList propertyList: Any) -> SettingValue? {
        guard !isSystemBacked, let raw = SettingValue(propertyList: propertyList) else { return nil }
        let coerced = Self.coerce(raw, to: valueType) ?? raw
        return validate(coerced).usableValue
    }

    static func coerce(_ value: SettingValue, to type: SettingValueType) -> SettingValue? {
        guard case .string(let text) = value else {
            if case .optional(let wrapped) = type { return coerce(value, to: wrapped) }
            if case .number = type, let number = value.doubleValue { return .double(number) }
            return value
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch type {
        case .bool:
            switch trimmed.lowercased() {
            case "yes", "true", "1", "on": return .bool(true)
            case "no", "false", "0", "off": return .bool(false)
            default: return nil
            }
        case .integer:
            return Int(trimmed).map(SettingValue.int)
        case .number:
            return Double(trimmed).map(SettingValue.double)
        case .optional(let wrapped):
            if trimmed.isEmpty || trimmed.lowercased() == "null" || trimmed.lowercased() == "nil" { return .null }
            return coerce(value, to: wrapped)
        case .list, .dictionary, .record:
            guard let data = trimmed.data(using: .utf8) else { return nil }
            return try? JSONDecoder().decode(SettingValue.self, from: data)
        case .enumeration, .string, .system:
            return value
        }
    }
}
