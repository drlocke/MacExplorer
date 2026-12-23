import Foundation

/// One line of the activity list: what a rule did with an item (RULE-007).
public struct RuleActivity: Hashable, Codable, Sendable, Identifiable {
    /// How a step ended.
    public enum Outcome: Hashable, Codable, Sendable {
        /// Done.
        case done
        /// Left out on purpose (the name was taken and the rule skips then).
        case skipped
        /// Failed with this message; the steps after it did not run.
        case failed(String)
    }

    /// One step.
    public struct Step: Hashable, Codable, Sendable {
        /// What was to be done.
        public var step: RuleStep
        /// How it ended.
        public var outcome: Outcome

        /// A step.
        public init(_ step: RuleStep, _ outcome: Outcome = .done) {
            self.step = step
            self.outcome = outcome
        }
    }

    /// The identity.
    public var id: UUID
    /// When.
    public var date: Date
    /// The rule.
    public var ruleID: UUID
    /// The name the rule had.
    public var ruleTitle: String
    /// The path of the item before.
    public var sourcePath: String
    /// The path after; `nil` when it went to the Trash.
    public var resultPath: String?
    /// The steps.
    public var steps: [Step]
    /// How to undo the steps, in the order they were done.
    public var undo: [UndoRecord]
    /// When the user undid it.
    public var undoneAt: Date?

    /// An activity.
    public init(
        id: UUID = UUID(), date: Date, ruleID: UUID, ruleTitle: String, sourcePath: String, resultPath: String? = nil, steps: [Step],
        undo: [UndoRecord] = [], undoneAt: Date? = nil
    ) {
        self.id = id
        self.date = date
        self.ruleID = ruleID
        self.ruleTitle = ruleTitle
        self.sourcePath = sourcePath
        self.resultPath = resultPath
        self.steps = steps
        self.undo = undo
        self.undoneAt = undoneAt
    }

    /// The display name of the item before.
    public var itemName: String { RuleSentence.folderName(sourcePath) }
    /// Whether a step failed.
    public var failure: String? {
        steps.lazy.compactMap { if case .failed(let message) = $0.outcome { message } else { nil } }.first
    }
    /// Whether Undo is offered.
    public var canUndo: Bool { !undo.isEmpty && undoneAt == nil }

    /// "Moved to “Invoices”, added …" as one line, or why it failed.
    public var details: String {
        if undoneAt != nil { return loc("rules.activity.undone") }
        if let failure { return failure }
        let done = steps.filter { $0.outcome == .done }.map { $0.step.title(folderName: RuleSentence.folderName) }
        return done.isEmpty ? loc("rules.activity.skipped") : done.joined(separator: ", ")
    }
}

/// Everything the rules remember between launches, apart from the rules themselves.
public struct RuleHistory: Hashable, Codable, Sendable {
    /// The most lines of the activity list.
    public static let activityLimit = 500

    /// What happened, newest first.
    public var activities: [RuleActivity] = []
    /// Which rule handled which item.
    public var ledger = RuleLedger()
    /// What the folders held when each rule last saw them.
    public var baselines: [UUID: RuleBaseline] = [:]
    /// When each rule last ran on its schedule.
    public var lastRuns: [UUID: Date] = [:]

    /// An empty history.
    public init() {}

    /// Adds lines to the activity list.
    public mutating func add(_ new: [RuleActivity]) {
        activities = Array((new.reversed() + activities).prefix(Self.activityLimit))
    }

    /// Forgets what a rule remembers, but not what it did.
    public mutating func forget(rule: UUID) {
        ledger.forget(rule: rule)
        baselines[rule] = nil
        lastRuns[rule] = nil
    }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        activities = c.value("activities", default: [])
        ledger = c.value("ledger", default: RuleLedger())
        baselines = c.value("baselines", default: [:])
        lastRuns = c.value("lastRuns", default: [:])
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        try c.encode(activities, forKey: RuleCodingKey("activities"))
        try c.encode(ledger, forKey: RuleCodingKey("ledger"))
        try c.encode(baselines, forKey: RuleCodingKey("baselines"))
        try c.encode(lastRuns, forKey: RuleCodingKey("lastRuns"))
    }
}
