import Foundation

/// Conditions of a rule with their combination; groups can contain groups (RULE-004).
public struct RuleConditionGroup: Hashable, Sendable, Identifiable {
    /// How the parts combine.
    public enum Mode: String, Hashable, Codable, Sendable, CaseIterable {
        /// Every part must be true.
        case all
        /// At least one part must be true.
        case any
        /// No part may be true.
        case none

        /// "all", "any", "none".
        public var title: String {
            switch self {
            case .all: loc("rules.mode.all")
            case .any: loc("rules.mode.any")
            case .none: loc("rules.mode.none")
            }
        }
    }

    /// The identity.
    public var id: UUID
    /// How the parts combine.
    public var mode: Mode
    /// The conditions and groups in order. An empty top-level group means every item.
    public var nodes: [RuleConditionNode]

    /// A group.
    public init(id: UUID = UUID(), mode: Mode = .all, nodes: [RuleConditionNode] = []) {
        self.id = id
        self.mode = mode
        self.nodes = nodes
    }

    /// A group of plain conditions.
    public init(_ mode: Mode = .all, _ conditions: [RuleCondition]) {
        self.init(mode: mode, nodes: conditions.map(RuleConditionNode.condition))
    }

    /// Every condition, also inside groups.
    public var allConditions: [RuleCondition] {
        nodes.flatMap { node -> [RuleCondition] in
            switch node {
            case .condition(let condition): [condition]
            case .group(let group): group.allConditions
            }
        }
    }

    func withNewIDs() -> RuleConditionGroup {
        RuleConditionGroup(mode: mode, nodes: nodes.map { node in
            switch node {
            case .condition(var condition):
                condition.id = UUID()
                return .condition(condition)
            case .group(let group): return .group(group.withNewIDs())
            }
        })
    }

    /// Changes the node with an identity, wherever it is; `nil` removes it. Returns whether the
    /// node was found.
    @discardableResult
    public mutating func updateNode(_ id: UUID, _ body: (RuleConditionNode) -> RuleConditionNode?) -> Bool {
        for index in nodes.indices {
            if nodes[index].id == id {
                if let changed = body(nodes[index]) { nodes[index] = changed } else { nodes.remove(at: index) }
                return true
            }
            if case .group(var group) = nodes[index], group.updateNode(id, body) {
                nodes[index] = .group(group)
                return true
            }
        }
        return false
    }

    /// Inserts a node after the node with an identity, in the same group.
    @discardableResult
    public mutating func insert(_ node: RuleConditionNode, after id: UUID) -> Bool {
        for index in nodes.indices {
            if nodes[index].id == id {
                nodes.insert(node, at: index + 1)
                return true
            }
            if case .group(var group) = nodes[index], group.insert(node, after: id) {
                nodes[index] = .group(group)
                return true
            }
        }
        return false
    }
}

/// One part of a group.
public indirect enum RuleConditionNode: Hashable, Sendable, Identifiable {
    /// One condition.
    case condition(RuleCondition)
    /// A nested group.
    case group(RuleConditionGroup)

    public var id: UUID {
        switch self {
        case .condition(let condition): condition.id
        case .group(let group): group.id
        }
    }
}

/// One condition: "[Kind] [is] [PDF]" (RULE-004).
///
/// Every value field exists for every subject, so switching the subject in the editor keeps what
/// was typed. Only the fields the subject uses are stored and compiled.
public struct RuleCondition: Hashable, Sendable, Identifiable {
    /// What is compared.
    public enum Subject: String, Hashable, Codable, Sendable, CaseIterable {
        case name, fileExtension, kind, size, dateCreated, dateModified, dateAdded, dateLastOpened, tags, contents, whereFrom, folderPath, search

        /// "Name", "Kind", "Downloaded from" …
        public var title: String {
            switch self {
            case .name: loc("rules.subject.name")
            case .fileExtension: loc("rules.subject.fileExtension")
            case .kind: loc("rules.subject.kind")
            case .size: loc("rules.subject.size")
            case .dateCreated: loc("rules.subject.dateCreated")
            case .dateModified: loc("rules.subject.dateModified")
            case .dateAdded: loc("rules.subject.dateAdded")
            case .dateLastOpened: loc("rules.subject.dateLastOpened")
            case .tags: loc("rules.subject.tags")
            case .contents: loc("rules.subject.contents")
            case .whereFrom: loc("rules.subject.whereFrom")
            case .folderPath: loc("rules.subject.folderPath")
            case .search: loc("rules.subject.search")
            }
        }

        /// The comparisons offered, the default first.
        public var comparisons: [Comparison] {
            switch self {
            case .name: [.contains, .doesNotContain, .is, .isNot, .beginsWith, .endsWith, .matches]
            case .fileExtension, .kind: [.is, .isNot]
            case .size: [.isLargerThan, .isSmallerThan]
            case .dateCreated, .dateModified, .dateAdded, .dateLastOpened: [.isOlderThan, .isWithinLast, .isBefore, .isAfter, .isOn]
            case .tags: [.is, .isNot, .isSet, .isNotSet]
            case .contents: [.contains, .doesNotContain]
            case .whereFrom, .folderPath: [.contains, .doesNotContain]
            case .search: [.matches, .doesNotMatch]
            }
        }

        /// Whether the subject is a date.
        public var isDate: Bool {
            switch self {
            case .dateCreated, .dateModified, .dateAdded, .dateLastOpened: true
            default: false
            }
        }
    }

    /// The comparisons.
    public enum Comparison: String, Hashable, Codable, Sendable, CaseIterable {
        case `is`, isNot, contains, doesNotContain, beginsWith, endsWith, matches, doesNotMatch
        case isLargerThan, isSmallerThan
        case isOlderThan, isWithinLast, isBefore, isAfter, isOn
        case isSet, isNotSet

        /// The words for a subject: "is", "contains", "is older than" … ("have" for tags).
        public func title(for subject: Subject) -> String {
            switch self {
            case .is: subject == .tags ? loc("rules.comparison.hasTag") : loc("rules.comparison.is")
            case .isNot: subject == .tags ? loc("rules.comparison.hasNotTag") : loc("rules.comparison.isNot")
            case .contains: loc("rules.comparison.contains")
            case .doesNotContain: loc("rules.comparison.doesNotContain")
            case .beginsWith: loc("rules.comparison.beginsWith")
            case .endsWith: loc("rules.comparison.endsWith")
            case .matches: subject == .search ? loc("rules.comparison.matchesSearch") : loc("rules.comparison.matches")
            case .doesNotMatch: loc("rules.comparison.doesNotMatch")
            case .isLargerThan: loc("rules.comparison.isLargerThan")
            case .isSmallerThan: loc("rules.comparison.isSmallerThan")
            case .isOlderThan: loc("rules.comparison.isOlderThan")
            case .isWithinLast: loc("rules.comparison.isWithinLast")
            case .isBefore: loc("rules.comparison.isBefore")
            case .isAfter: loc("rules.comparison.isAfter")
            case .isOn: loc("rules.comparison.isOn")
            case .isSet: loc("rules.comparison.isSet")
            case .isNotSet: loc("rules.comparison.isNotSet")
            }
        }

        /// Whether the comparison is a length of time ("older than 30 days").
        public var usesAge: Bool { self == .isOlderThan || self == .isWithinLast }
    }

    /// The units of a size (1 KB = 1,024 bytes, D-03).
    public enum SizeUnit: String, Hashable, Codable, Sendable, CaseIterable {
        case kilobytes, megabytes, gigabytes

        /// "KB", "MB", "GB".
        public var title: String {
            switch self {
            case .kilobytes: loc("rules.unit.kilobytes")
            case .megabytes: loc("rules.unit.megabytes")
            case .gigabytes: loc("rules.unit.gigabytes")
            }
        }

        var bytes: Double {
            switch self {
            case .kilobytes: 1_024
            case .megabytes: 1_048_576
            case .gigabytes: 1_073_741_824
            }
        }
    }

    /// The units of an age.
    public enum AgeUnit: String, Hashable, Codable, Sendable, CaseIterable {
        case hours, days, weeks, months, years

        /// "days", "weeks" …
        public func title(for amount: Int) -> String {
            switch self {
            case .hours: amount == 1 ? loc("rules.age.hour") : loc("rules.age.hours")
            case .days: amount == 1 ? loc("rules.age.day") : loc("rules.age.days")
            case .weeks: amount == 1 ? loc("rules.age.week") : loc("rules.age.weeks")
            case .months: amount == 1 ? loc("rules.age.month") : loc("rules.age.months")
            case .years: amount == 1 ? loc("rules.age.year") : loc("rules.age.years")
            }
        }

        var component: Calendar.Component {
            switch self {
            case .hours: .hour
            case .days: .day
            case .weeks: .weekOfYear
            case .months: .month
            case .years: .year
            }
        }
    }

    /// The identity.
    public var id: UUID
    /// What is compared.
    public private(set) var subject: Subject
    /// How it is compared.
    public var comparison: Comparison
    /// The text of name, extension, contents, source, folder and search conditions, and the tag.
    public var text: String
    /// The kind.
    public var kind: RuleItemKind
    /// The size in ``sizeUnit``.
    public var size: Double
    /// The unit of the size.
    public var sizeUnit: SizeUnit
    /// The age in ``ageUnit``.
    public var age: Int
    /// The unit of the age.
    public var ageUnit: AgeUnit
    /// The day of before, after and on.
    public var date: Date
    /// A condition of a newer version as it was read.
    var unsupported: SettingValue?

    /// A condition; the comparison defaults to the subject's first one.
    public init(
        id: UUID = UUID(), _ subject: Subject = .kind, _ comparison: Comparison? = nil, text: String = "", kind: RuleItemKind = .pdf,
        size: Double = 100, sizeUnit: SizeUnit = .megabytes, age: Int = 30, ageUnit: AgeUnit = .days, date: Date = Date()
    ) {
        self.id = id
        self.subject = subject
        self.comparison = comparison ?? subject.comparisons[0]
        self.text = text
        self.kind = kind
        self.size = size
        self.sizeUnit = sizeUnit
        self.age = age
        self.ageUnit = ageUnit
        self.date = date
    }

    /// Conditions this version cannot read at all; a group of a newer version becomes a part of
    /// an "all" group, which means the same there.
    static func unreadable(_ value: SettingValue) -> RuleCondition {
        var condition = RuleCondition(.name)
        condition.unsupported = value
        return condition
    }

    /// Changes the subject; the comparison follows when the new subject does not offer it.
    public mutating func setSubject(_ subject: Subject) {
        self.subject = subject
        if !subject.comparisons.contains(comparison) { comparison = subject.comparisons[0] }
    }

    /// Whether the condition comes from a newer version.
    public var isUnsupported: Bool { unsupported != nil }

    /// The control the value needs.
    public enum ValueKind: Hashable, Sendable {
        case text, kind, size, age, date, tag, nothing
    }

    /// The control the value needs.
    public var valueKind: ValueKind {
        switch subject {
        case .kind: .kind
        case .size: .size
        case .tags: comparison == .isSet || comparison == .isNotSet ? .nothing : .tag
        case .dateCreated, .dateModified, .dateAdded, .dateLastOpened: comparison.usesAge ? .age : .date
        case .name, .fileExtension, .contents, .whereFrom, .folderPath, .search: .text
        }
    }

    /// Whether a value is missing.
    public var isIncomplete: Bool {
        switch valueKind {
        case .text, .tag: text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        case .size: size <= 0
        case .age: age <= 0
        case .kind, .date, .nothing: false
        }
    }

    /// The extensions typed into an extension condition ("pdf, .docx" → pdf, docx).
    public var extensions: [String] {
        text.lowercased().split { $0 == "," || $0 == ";" || $0.isWhitespace }.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".*")) }
            .filter { !$0.isEmpty }
    }
}

/// The kinds a rule offers, in menu order: more everyday words than the search kinds, each made
/// of a search condition (RULE-004).
public enum RuleItemKind: String, Hashable, Codable, Sendable, CaseIterable {
    case document, pdf, image, screenshot, video, audio, archive, diskImage, application, model3D, font, folder

    /// "PDF", "Image", "3D model" …
    public var title: String {
        switch self {
        case .document: loc("rules.kind.document")
        case .pdf: loc("rules.kind.pdf")
        case .image: loc("rules.kind.image")
        case .screenshot: loc("rules.kind.screenshot")
        case .video: loc("rules.kind.video")
        case .audio: loc("rules.kind.audio")
        case .archive: loc("rules.kind.archive")
        case .diskImage: loc("rules.kind.diskImage")
        case .application: loc("rules.kind.application")
        case .model3D: loc("rules.kind.model3D")
        case .font: loc("rules.kind.font")
        case .folder: loc("rules.kind.folder")
        }
    }

    /// The name of a folder for items of the kind: "Images", "3D Models" (the placeholder Kind).
    public var folderName: String {
        switch self {
        case .document: loc("rules.kindFolder.document")
        case .pdf: loc("rules.kindFolder.pdf")
        case .image: loc("rules.kindFolder.image")
        case .screenshot: loc("rules.kindFolder.screenshot")
        case .video: loc("rules.kindFolder.video")
        case .audio: loc("rules.kindFolder.audio")
        case .archive: loc("rules.kindFolder.archive")
        case .diskImage: loc("rules.kindFolder.diskImage")
        case .application: loc("rules.kindFolder.application")
        case .model3D: loc("rules.kindFolder.model3D")
        case .font: loc("rules.kindFolder.font")
        case .folder: loc("rules.kindFolder.folder")
        }
    }

    /// The folder name of items without one of the kinds.
    public static var otherFolderName: String { loc("rules.kindFolder.other") }

    /// The SF Symbol.
    public var symbolName: String {
        switch self {
        case .document: "doc.text"
        case .pdf: "doc.richtext"
        case .image: "photo"
        case .screenshot: "camera.viewfinder"
        case .video: "film"
        case .audio: "music.note"
        case .archive: "doc.zipper"
        case .diskImage: "externaldrive"
        case .application: "app"
        case .model3D: "cube"
        case .font: "textformat"
        case .folder: "folder"
        }
    }

    /// The kind that names an item's folder, the most specific one first; `nil` for other items.
    public static func primary(of item: FileItem) -> RuleItemKind? {
        let order: [RuleItemKind] = [.folder, .pdf, .model3D, .diskImage, .archive, .application, .font, .image, .video, .audio, .document]
        return order.first { AQSEvaluator(query: $0.query).matches(item) }
    }

    /// The marker macOS sets on screenshots.
    public static let screenCaptureAttribute = "kMDItemIsScreenCapture"

    /// The search condition of the kind.
    public var query: SearchQuery {
        switch self {
        case .document: Self.search(.document)
        case .pdf: .or([Self.type("com.adobe.pdf"), Self.anyExtension(["pdf"])])
        case .image: Self.search(.picture)
        case .screenshot:
            .or([
                .restriction(.init(property: .spotlightAttribute(Self.screenCaptureAttribute), comparison: .equal, value: .bool(true))),
                .and([Self.search(.picture), .or(Self.screenshotNames.map {
                    .restriction(.init(property: .properties([.fileName], .string), comparison: .startsWith, value: .text($0, isPhrase: false)))
                })]),
            ])
        case .video: Self.search(.video)
        case .audio: Self.search(.music)
        case .archive: .and([.or([Self.type("public.archive"), Self.anyExtension(Self.archiveExtensions)]), .not(RuleItemKind.diskImage.query)])
        case .diskImage: .or([Self.type("public.disk-image"), Self.anyExtension(["dmg", "iso", "img", "sparseimage"])])
        case .application: .or([Self.type("com.apple.application-bundle"), Self.anyExtension(["app"])])
        case .model3D: .or([Self.type("public.3d-content"), Self.anyExtension(Self.modelExtensions)])
        case .font: .or([Self.type("public.font"), Self.anyExtension(["ttf", "otf", "ttc", "woff", "woff2"])])
        case .folder: Self.search(.folder)
        }
    }

    static let archiveExtensions = ["zip", "7z", "rar", "tar", "gz", "tgz", "bz2", "tbz2", "xz", "txz", "zst", "tzst"]
    static let modelExtensions = ["3mf", "stl", "obj", "step", "stp", "ply", "gltf", "glb", "usdz", "blend", "f3d", "iges", "igs", "scad", "amf"]
    /// The names macOS gives screenshots in English (now and before macOS 11) and German.
    static let screenshotNames = ["Screenshot", "Screen Shot", "Bildschirmfoto"]

    private static func search(_ kind: KindMap.Kind) -> SearchQuery {
        .restriction(.init(property: .properties([.kind], .kind), comparison: .equal, value: .kind(kind)))
    }

    private static func type(_ identifier: String) -> SearchQuery {
        .restriction(.init(property: .properties([.uti], .string), comparison: .equal, value: .text(identifier, isPhrase: true)))
    }

    private static func anyExtension(_ extensions: [String]) -> SearchQuery {
        .or(extensions.map { .restriction(.init(property: .properties([.extension], .string), comparison: .equal, value: .text($0, isPhrase: true))) })
    }
}

// MARK: - Coding

extension RuleConditionGroup: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        let mode = try c.decode(Mode.self, forKey: RuleCodingKey("mode"))
        self.init(id: c.value("id", default: UUID()), mode: mode, nodes: try c.decode([RuleConditionNode].self, forKey: RuleCodingKey("nodes")))
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        try c.encode(id, forKey: RuleCodingKey("id"))
        try c.encode(mode, forKey: RuleCodingKey("mode"))
        try c.encode(nodes, forKey: RuleCodingKey("nodes"))
    }
}

extension RuleConditionNode: Codable {
    public init(from decoder: any Decoder) throws {
        // A group has nodes, a condition a subject; a group that cannot be read is kept as an
        // unsupported condition.
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        if c.contains(RuleCodingKey("nodes")), let group = try? RuleConditionGroup(from: decoder) {
            self = .group(group)
        } else {
            self = .condition(try RuleCondition(from: decoder))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .condition(let condition): try condition.encode(to: encoder)
        case .group(let group): try group.encode(to: encoder)
        }
    }
}

extension RuleCondition: Codable {
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: RuleCodingKey.self)
        let subject = try? c.decode(Subject.self, forKey: RuleCodingKey("subject"))
        let comparison = try? c.decode(Comparison.self, forKey: RuleCodingKey("comparison"))
        let kind = try? c.decodeIfPresent(RuleItemKind.self, forKey: RuleCodingKey("kind"))
        // A missing value of this condition stays empty; the values of other subjects start with
        // the usual suggestions, for when the user picks another subject.
        self.init(id: c.value("id", default: UUID()), subject ?? .name, comparison, text: c.value("text", default: ""), kind: (kind ?? nil) ?? .pdf)
        size = c.value("size", default: valueKind == .size ? 0 : size)
        sizeUnit = c.value("sizeUnit", default: sizeUnit)
        age = c.value("age", default: valueKind == .age ? 0 : age)
        ageUnit = c.value("ageUnit", default: ageUnit)
        date = c.value("date", default: valueKind == .date ? .distantPast : date)
        let isKnown = subject.map { known in comparison.map { known.comparisons.contains($0) } ?? false } ?? false
        if !isKnown || (subject == .kind && (kind ?? nil) == nil) { unsupported = try SettingValue(from: decoder) }
    }

    public func encode(to encoder: any Encoder) throws {
        if let unsupported, unsupported != .null {
            try unsupported.encode(to: encoder)
            return
        }
        var c = encoder.container(keyedBy: RuleCodingKey.self)
        try c.encode(id, forKey: RuleCodingKey("id"))
        guard unsupported == nil else { return }
        try c.encode(subject, forKey: RuleCodingKey("subject"))
        try c.encode(comparison, forKey: RuleCodingKey("comparison"))
        switch valueKind {
        case .text, .tag: try c.encode(text, forKey: RuleCodingKey("text"))
        case .kind: try c.encode(kind, forKey: RuleCodingKey("kind"))
        case .size:
            try c.encode(size, forKey: RuleCodingKey("size"))
            try c.encode(sizeUnit, forKey: RuleCodingKey("sizeUnit"))
        case .age:
            try c.encode(age, forKey: RuleCodingKey("age"))
            try c.encode(ageUnit, forKey: RuleCodingKey("ageUnit"))
        case .date: try c.encode(date, forKey: RuleCodingKey("date"))
        case .nothing: break
        }
    }
}
