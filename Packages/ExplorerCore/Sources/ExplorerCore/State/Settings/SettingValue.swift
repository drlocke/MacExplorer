import Foundation

/// A JSON value as stored in the flat `values` map of the settings document (Appendix B §B.5.1).
///
/// Settings are persisted as `{ "schemaVersion": <Int>, "values": { "<dotted key>": <JSON value> } }`.
/// Keeping the raw JSON value (instead of decoding straight into typed properties) is what makes
/// the document tolerant: unknown keys written by a newer version survive every write, invalid
/// values stay stored untouched while the session uses the default (§B.5.4), and migrations are
/// pure functions over the map (§B.5.3).
public enum SettingValue: Hashable, Sendable {
    /// JSON `null` (an optional setting without value).
    case null
    /// A Boolean.
    case bool(Bool)
    /// An integer.
    case int(Int)
    /// A floating-point number.
    case double(Double)
    /// A string (also the stored form of enum values).
    case string(String)
    /// An array.
    case array([SettingValue])
    /// An object (records such as the global shortcut).
    case object([String: SettingValue])

    /// The Boolean payload, if the value is a Boolean.
    public var boolValue: Bool? {
        if case .bool(let value) = self { return value }
        return nil
    }

    /// The integer payload. Integral doubles (`3.0`) are accepted because JSON does not
    /// distinguish them.
    public var intValue: Int? {
        switch self {
        case .int(let value): return value
        case .double(let value):
            guard value.isFinite, value.rounded() == value, abs(value) < 9.0e15 else { return nil }
            return Int(value)
        default: return nil
        }
    }

    /// The numeric payload as a `Double` (integers are converted).
    public var doubleValue: Double? {
        switch self {
        case .int(let value): return Double(value)
        case .double(let value): return value.isFinite ? value : nil
        default: return nil
        }
    }

    /// The string payload, if the value is a string.
    public var stringValue: String? {
        if case .string(let value) = self { return value }
        return nil
    }

    /// The elements, if the value is an array.
    public var arrayValue: [SettingValue]? {
        if case .array(let value) = self { return value }
        return nil
    }

    /// The members, if the value is an object.
    public var objectValue: [String: SettingValue]? {
        if case .object(let value) = self { return value }
        return nil
    }

    /// Whether the value is JSON `null`.
    public var isNull: Bool {
        if case .null = self { return true }
        return false
    }
}

// MARK: - Codable (JSON)

extension SettingValue: Codable {
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .int(value)
        } else if let value = try? container.decode(Double.self) {
            self = .double(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([SettingValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: SettingValue].self) {
            self = .object(value)
        } else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unsupported JSON value")
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .int(let value): try container.encode(value)
        case .double(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }
}

// MARK: - Property lists (managed settings, launch arguments)

extension SettingValue {
    /// Converts a property-list value (as returned by `UserDefaults` for managed keys and for the
    /// argument domain, Appendix B §B.5.5) into a setting value.
    ///
    /// `NSNumber` Booleans become `.bool`, integral numbers `.int`, other numbers `.double`;
    /// strings, arrays and dictionaries convert recursively; `Date` becomes an ISO 8601 string and
    /// `Data` a Base64 string. Returns `nil` for anything else.
    public init?(propertyList value: Any) {
        switch value {
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else if CFNumberIsFloatType(number) {
                let double = number.doubleValue
                if double.isFinite, double.rounded() == double, abs(double) < 9.0e15 {
                    self = .int(Int(double))
                } else {
                    self = .double(double)
                }
            } else {
                self = .int(number.intValue)
            }
        case let string as String:
            self = .string(string)
        case let date as Date:
            self = .string(date.formatted(.iso8601))
        case let data as Data:
            self = .string(data.base64EncodedString())
        case let array as [Any]:
            var elements: [SettingValue] = []
            elements.reserveCapacity(array.count)
            for element in array {
                guard let converted = SettingValue(propertyList: element) else { return nil }
                elements.append(converted)
            }
            self = .array(elements)
        case let dictionary as [String: Any]:
            var members: [String: SettingValue] = [:]
            for (key, element) in dictionary {
                guard let converted = SettingValue(propertyList: element) else { return nil }
                members[key] = converted
            }
            self = .object(members)
        default:
            return nil
        }
    }

    /// Encodes any `Encodable` value into a setting value (used for structured settings such as
    /// `ui.createArchive.lastOptions`).
    public init<T: Encodable>(encoding value: T) throws {
        let data = try JSONEncoder().encode(value)
        self = try JSONDecoder().decode(SettingValue.self, from: data)
    }

    /// Decodes a structured value from this setting value.
    public func decoded<T: Decodable>(as type: T.Type) throws -> T {
        let data = try JSONEncoder().encode(self)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

// MARK: - Typed conversion

/// A Swift type that can be stored as a setting value.
///
/// Conversions are strict: `init(settingValue:)` returns `nil` for a value of the wrong shape,
/// which makes the setting fall back to its default (Appendix B §B.5.4).
public protocol SettingValueConvertible: Sendable {
    /// Creates the typed value, or returns `nil` when `settingValue` has the wrong shape.
    init?(settingValue: SettingValue)
    /// The JSON form of the value.
    var settingValue: SettingValue { get }
}

extension Bool: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        guard let value = settingValue.boolValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .bool(self) }
}

extension Int: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        guard let value = settingValue.intValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .int(self) }
}

extension Double: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        guard let value = settingValue.doubleValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .double(self) }
}

extension String: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        guard let value = settingValue.stringValue else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .string(self) }
}

extension Optional: SettingValueConvertible where Wrapped: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        if settingValue.isNull {
            self = .none
        } else if let wrapped = Wrapped(settingValue: settingValue) {
            self = .some(wrapped)
        } else {
            return nil
        }
    }

    public var settingValue: SettingValue {
        switch self {
        case .none: .null
        case .some(let wrapped): wrapped.settingValue
        }
    }
}

extension Array: SettingValueConvertible where Element: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        guard let elements = settingValue.arrayValue else { return nil }
        var result: [Element] = []
        result.reserveCapacity(elements.count)
        for element in elements {
            guard let converted = Element(settingValue: element) else { return nil }
            result.append(converted)
        }
        self = result
    }

    public var settingValue: SettingValue { .array(map(\.settingValue)) }
}

extension Dictionary: SettingValueConvertible where Key == String, Value: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        guard let members = settingValue.objectValue else { return nil }
        var result: [String: Value] = [:]
        for (key, member) in members {
            guard let converted = Value(settingValue: member) else { return nil }
            result[key] = converted
        }
        self = result
    }

    public var settingValue: SettingValue { .object(mapValues(\.settingValue)) }
}

extension CommandID: SettingValueConvertible {
    public init?(settingValue: SettingValue) {
        guard let value = settingValue.stringValue, !value.isEmpty else { return nil }
        self.init(rawValue: value)
    }

    public var settingValue: SettingValue { .string(rawValue) }
}

/// Default conversion for `String`-backed setting enums: the raw value is the stored value.
public protocol SettingEnum: RawRepresentable, CaseIterable, Codable, Hashable, SettingValueConvertible
    where RawValue == String, AllCases: Sendable {}

extension SettingEnum {
    public init?(settingValue: SettingValue) {
        guard let raw = settingValue.stringValue, let value = Self(rawValue: raw) else { return nil }
        self = value
    }

    public var settingValue: SettingValue { .string(rawValue) }

    /// The stored raw values of every case, in declaration order.
    public static var storedValues: [String] { allCases.map(\.rawValue) }
}

/// Default conversion for structured settings: the JSON encoding of the value.
public protocol SettingRecord: Codable, Hashable, SettingValueConvertible {}

extension SettingRecord {
    public init?(settingValue: SettingValue) {
        guard case .object = settingValue, let value = try? settingValue.decoded(as: Self.self) else { return nil }
        self = value
    }

    public var settingValue: SettingValue {
        (try? SettingValue(encoding: self)) ?? .null
    }
}
