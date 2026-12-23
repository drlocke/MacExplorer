import Foundation

/// An automatic rule (RULE-001): "When an item appears in this folder and all of these are true,
/// then do this". The model is a plain value: ``RuleQueryCompiler`` turns the conditions into a
/// ``SearchQuery``, ``RulePlanner`` turns the actions into steps, and the rules center of
/// ExplorerModel watches folders and runs the steps.
///
/// Decoding is tolerant: missing fields get their defaults, fields of a newer version are kept
/// and written back, and conditions or actions this version does not know are kept as they are.
/// A rule with such a part cannot be turned on (``RuleIssue/unsupportedPart``), because leaving
/// out a condition would make it match more than the user wanted.
public struct FileRule: Hashable, Sendable, Identifiable {
    /// The identity.
    public var id: UUID
    /// The name the user gave it; empty names show ``RuleSentence/automaticName``.
    public var name: String
    /// Whether the rule runs. New, duplicated and imported rules are off (RULE-008).
    public var isEnabled: Bool
    /// What starts the rule.
    public var trigger: RuleTrigger
    /// The watched folder (a POSIX path; empty until the user chose one).
    public var folderPath: String
    /// Whether items inside subfolders count, too.
    public var includesSubfolders: Bool
    /// Which items the rule handles.
    public var conditions: RuleConditionGroup
    /// What happens to them, in order.
    public var actions: [RuleAction]
    /// What happens when a name is taken.
    public var conflicts: RuleConflictPolicy
    /// When the rule was turned on: only items that appeared (or changed) since then count.
    public var activeSince: Date?
    /// The user chose to include the items that were already there when the rule was turned on.
    public var includesExistingItems: Bool
    /// Why the rule paused itself (RULE-009); turning it on again clears it.
    public var pause: RulePause?
    /// Fields of a newer version, written back unchanged.
    var unknownFields: [String: SettingValue]

    /// A rule; off unless stated otherwise.
    public init(
        id: UUID = UUID(), name: String = "", isEnabled: Bool = false, trigger: RuleTrigger = RuleTrigger(), folderPath: String = "",
        includesSubfolders: Bool = false, conditions: RuleConditionGroup = RuleConditionGroup(), actions: [RuleAction] = [],
        conflicts: RuleConflictPolicy = .keepBoth, activeSince: Date? = nil, includesExistingItems: Bool = false, pause: RulePause? = nil
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.folderPath = folderPath
        self.includesSubfolders = includesSubfolders
        self.conditions = conditions
        self.actions = actions
        self.conflicts = conflicts
        self.activeSince = activeSince
        self.includesExistingItems = includesExistingItems
        self.pause = pause
        unknownFields = [:]
    }

    /// A copy with new identities that is off (Duplicate, Import).
    public func copy(named name: String? = nil) -> FileRule {
        var copy = self
        copy.id = UUID()
        copy.name = name ?? self.name
        copy.turnOff()
        copy.conditions = conditions.withNewIDs()
        copy.actions = actions.map { action in
            var action = action
            action.id = UUID()
            return action
        }
        return copy
    }

    /// Turns the rule on from `date` on.
    public mutating func turnOn(at date: Date, includingExistingItems: Bool) {
        isEnabled = true
        activeSince = date
        includesExistingItems = includingExistingItems
        pause = nil
    }

    /// Turns the rule off.
    public mutating func turnOff() {
        isEnabled = false
        activeSince = nil
        includesExistingItems = false
        pause = nil
    }

    /// Whether two rules do the same (name and state left out): decides whether an edited rule
    /// has changes to apply. Values that the chosen subject or action does not use do not count.
    public func behavesLike(_ other: FileRule) -> Bool {
        guard folderPath == other.folderPath, includesSubfolders == other.includesSubfolders, conflicts == other.conflicts else { return false }
        return Self.isSame(trigger, other.trigger) && Self.isSame(conditions, other.conditions) && Self.isSame(actions, other.actions)
    }

    /// Whether two parts are equal, or are stored in the same way.
    private static func isSame<Part: Equatable & Encodable>(_ part: Part, _ other: Part) -> Bool {
        if part == other { return true }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        guard let data = try? encoder.encode(part) else { return false }
        return data == (try? encoder.encode(other))
    }
}

/// What happens when the target already has an item with the name (RULE-006).
public enum RuleConflictPolicy: String, Hashable, Codable, Sendable, CaseIterable {
    /// The incoming item gets " (2)" (default).
    case keepBoth
    /// The item stays where it is.
    case skip
    /// The existing item goes to the Trash.
    case replace

    /// "Keep both", "Skip the item", "Replace, old item to the Trash".
    public var title: String {
        switch self {
        case .keepBoth: loc("rules.conflict.keepBoth")
        case .skip: loc("rules.conflict.skip")
        case .replace: loc("rules.conflict.replace")
        }
    }
}

/// Why a rule paused itself (RULE-009).
public struct RulePause: Hashable, Codable, Sendable {
    /// The reasons.
    public enum Reason: String, Hashable, Codable, Sendable {
        /// The same item came back again and again.
        case sameItem
        /// More items in a short time than any folder normally gets.
        case tooManyItems
    }

    /// The reason.
    public var reason: Reason
    /// When the rule paused.
    public var date: Date
    /// The item that kept coming back.
    public var itemName: String?

    /// A pause.
    public init(reason: Reason, date: Date, itemName: String? = nil) {
        self.reason = reason
        self.date = date
        self.itemName = itemName
    }

    /// "Paused: “report.pdf” came back again and again. …"
    public var message: String {
        switch reason {
        case .sameItem: loc("rules.pause.sameItem \(itemName ?? "")")
        case .tooManyItems: loc("rules.pause.tooManyItems \(RuleRateGuard.itemLimit)")
        }
    }
}

// MARK: - Trigger

/// What starts a rule (RULE-002).
public struct RuleTrigger: Hashable, Sendable {
    /// The events.
    public enum Event: String, Hashable, Codable, Sendable, CaseIterable {
        /// A new item in the folder.
        case itemAdded
        /// An item in the folder whose contents changed.
        case itemChanged
        /// At a time.
        case schedule
        /// The drive with the folder was connected.
        case driveConnected
        /// Only Run Now.
        case manual

        /// The words of the sentence: "appears", "changes" …
        public var title: String {
            switch self {
            case .itemAdded: loc("rules.trigger.itemAdded")
            case .itemChanged: loc("rules.trigger.itemChanged")
            case .schedule: loc("rules.trigger.schedule")
            case .driveConnected: loc("rules.trigger.driveConnected")
            case .manual: loc("rules.trigger.manual")
            }
        }

        /// Whether the rule looks at the whole folder each time, so that an item can match long
        /// after it appeared (instead of right when it appears or changes).
        public var looksAtWholeFolder: Bool {
            switch self {
            case .schedule, .driveConnected, .manual: true
            case .itemAdded, .itemChanged: false
            }
        }
    }

    /// The event.
    public var event: Event
    /// When a scheduled rule runs.
    public var schedule: RuleSchedule

    /// A trigger; new items by default.
    public init(_ event: Event = .itemAdded, schedule: RuleSchedule = RuleSchedule()) {
        self.event = event
        self.schedule = schedule
    }
}

/// The times of a scheduled rule (RULE-002).
public struct RuleSchedule: Hashable, Codable, Sendable {
    /// How often.
    public enum Interval: String, Hashable, Codable, Sendable, CaseIterable {
        /// Every hour at the minute.
        case hour
        /// Every day at the time.
        case day
        /// Every week on the weekday at the time.
        case week

        /// "every hour", "every day", "every week".
        public var title: String {
            switch self {
            case .hour: loc("rules.schedule.hour")
            case .day: loc("rules.schedule.day")
            case .week: loc("rules.schedule.week")
            }
        }
    }

    /// How often.
    public var interval: Interval
    /// The hour (0–23).
    public var hour: Int
    /// The minute (0–59).
    public var minute: Int
    /// The weekday of `Calendar` (1 = Sunday … 7 = Saturday).
    public var weekday: Int

    /// A schedule; every day at 9:00 by default. Values out of range are clamped.
    public init(interval: Interval = .day, hour: Int = 9, minute: Int = 0, weekday: Int = 2) {
        self.interval = interval
        self.hour = min(max(hour, 0), 23)
        self.minute = min(max(minute, 0), 59)
        self.weekday = min(max(weekday, 1), 7)
    }

    /// The next time after `date`.
    public func next(after date: Date, calendar: Calendar) -> Date {
        calendar.nextDate(after: date, matching: components, matchingPolicy: .nextTime) ?? date.addingTimeInterval(fallbackInterval)
    }

    /// The latest time at or before `date`.
    public func latest(before date: Date, calendar: Calendar) -> Date {
        // One second later, so a schedule that is due exactly now counts.
        calendar.nextDate(after: date.addingTimeInterval(1), matching: components, matchingPolicy: .nextTime, direction: .backward)
            ?? date.addingTimeInterval(-fallbackInterval)
    }

    /// Whether a run is due: a scheduled time passed since the last run (also while the app was
    /// closed or the Mac slept).
    public func isDue(lastRun: Date, now: Date, calendar: Calendar) -> Bool {
        latest(before: now, calendar: calendar) > lastRun
    }

    private var components: DateComponents {
        switch interval {
        case .hour: DateComponents(minute: minute, second: 0)
        case .day: DateComponents(hour: hour, minute: minute, second: 0)
        case .week: DateComponents(hour: hour, minute: minute, second: 0, weekday: weekday)
        }
    }

    private var fallbackInterval: TimeInterval {
        switch interval {
        case .hour: 3_600
        case .day: 86_400
        case .week: 604_800
        }
    }
}

// MARK: - Coding

/// A dynamic key of the rule records.
struct RuleCodingKey: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
}

extension KeyedDecodingContainer<RuleCodingKey> {
    /// The value of a key, or the default when it is missing or has another form.
    func value<T: Decodable>(_ key: String, default fallback: T) -> T {
        (try? decodeIfPresent(T.self, forKey: RuleCodingKey(key))) ?? fallback
    }

    /// The values of the keys this version does not know.
    func unknownFields(known: Set<String>) -> [String: SettingValue] {
        allKeys.filter { !known.contains($0.stringValue) }.reduce(into: [:]) { fields, key in
            fields[key.stringValue] = try? decode(SettingValue.self, forKey: key)
        }
    }
}

extension FileRule: Codable {
    private static let knownKeys: Set<String> = [
        "id", "name", "isEnabled", "trigger", "folder", "includesSubfolders", "conditions", "actions", "conflicts", "activeSince",
        "includesExistingItems", "pause",
    ]

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        self.init(
            id: c.value("id", default: UUID()), name: c.value("name", default: ""), isEnabled: c.value("isEnabled", default: false),
            trigger: c.value("trigger", default: RuleTrigger(.manual)), folderPath: c.value("folder", default: ""),
            includesSubfolders: c.value("includesSubfolders", default: false),
            conditions: c.value("conditions", default: RuleConditionGroup(nodes: [
                .condition(.unreadable(c.value("conditions", default: SettingValue.null))),
            ])),
            actions: c.value("actions", default: []), conflicts: c.value("conflicts", default: .keepBoth),
            activeSince: c.value("activeSince", default: nil), includesExistingItems: c.value("includesExistingItems", default: false),
            pause: c.value("pause", default: nil)
        )
        unknownFields = c.unknownFields(known: Self.knownKeys)
        // An unknown trigger or part never runs with a guess.
        if isEnabled, !issues(homeDirectory: nil).isEmpty || activeSince == nil { turnOff() }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        for (key, value) in unknownFields { try c.encode(value, forKey: RuleCodingKey(key)) }
        try c.encode(id, forKey: RuleCodingKey("id"))
        try c.encode(name, forKey: RuleCodingKey("name"))
        try c.encode(isEnabled, forKey: RuleCodingKey("isEnabled"))
        try c.encode(trigger, forKey: RuleCodingKey("trigger"))
        try c.encode(folderPath, forKey: RuleCodingKey("folder"))
        try c.encode(includesSubfolders, forKey: RuleCodingKey("includesSubfolders"))
        try c.encode(conditions, forKey: RuleCodingKey("conditions"))
        try c.encode(actions, forKey: RuleCodingKey("actions"))
        try c.encode(conflicts, forKey: RuleCodingKey("conflicts"))
        try c.encodeIfPresent(activeSince, forKey: RuleCodingKey("activeSince"))
        try c.encode(includesExistingItems, forKey: RuleCodingKey("includesExistingItems"))
        try c.encodeIfPresent(pause, forKey: RuleCodingKey("pause"))
    }
}

extension RuleTrigger: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        // A trigger of a newer version never fires by itself.
        self.init(c.value("event", default: Event.manual), schedule: c.value("schedule", default: RuleSchedule()))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        try c.encode(event, forKey: RuleCodingKey("event"))
        if event == .schedule { try c.encode(schedule, forKey: RuleCodingKey("schedule")) }
    }
}
