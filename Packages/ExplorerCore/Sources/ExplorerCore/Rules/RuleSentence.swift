import Foundation

/// The plain words of a rule: the line in the list, the automatic name and the lines of the
/// activity (RULE-001).
public enum RuleSentence {
    /// The name shown for a rule without a name: "PDF from Downloads", "New rule".
    public static func automaticName(for rule: FileRule) -> String {
        guard !rule.folderPath.isEmpty else { return loc("rules.name.new") }
        let folder = folderName(rule.folderPath)
        let conditions = rule.conditions.allConditions
        if rule.conditions.mode != .none, let first = conditions.first, conditions.count == 1, first.comparison == .is {
            switch first.subject {
            case .kind: return loc("rules.name.whatFromFolder \(first.kind.title) \(folder)")
            case .fileExtension where !first.isIncomplete:
                let extensions = first.extensions.joined(separator: ", ").uppercased()
                return loc("rules.name.whatFromFolder \(extensions) \(folder)")
            default: break
            }
        }
        return loc("rules.name.fromFolder \(folder)")
    }

    /// The name of a rule, or its automatic name.
    public static func title(of rule: FileRule) -> String {
        let name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return name.isEmpty ? automaticName(for: rule) : name
    }

    /// One plain line: "New in Downloads, kind is PDF: move to Invoices, add tag Invoice".
    public static func summary(of rule: FileRule) -> String {
        guard !rule.folderPath.isEmpty else { return loc("rules.summary.noFolder") }
        let folder = folderName(rule.folderPath)
        let start = switch rule.trigger.event {
        case .itemAdded: loc("rules.summary.itemAdded \(folder)")
        case .itemChanged: loc("rules.summary.itemChanged \(folder)")
        case .schedule: loc("rules.summary.schedule \(schedule(rule.trigger.schedule)) \(folder)")
        case .driveConnected: loc("rules.summary.driveConnected \(folder)")
        case .manual: loc("rules.summary.manual \(folder)")
        }
        let conditions = conditions(rule.conditions)
        let when = conditions.isEmpty ? start : loc("rules.summary.when \(start) \(conditions)")
        let actions = rule.actions.map(action).joined(separator: ", ")
        return actions.isEmpty ? when : loc("rules.summary.then \(when) \(actions)")
    }

    /// "every day at 09:00", "every Monday at 09:00", "every hour".
    public static func schedule(_ schedule: RuleSchedule, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let time = time(hour: schedule.hour, minute: schedule.minute, calendar: calendar, locale: locale)
        switch schedule.interval {
        case .hour: return loc("rules.schedule.everyHour \(RenamePlan.padded(schedule.minute, digits: 2))")
        case .day: return loc("rules.schedule.everyDay \(time)")
        case .week: return loc("rules.schedule.everyWeek \(weekday(schedule.weekday, locale: locale)) \(time)")
        }
    }

    /// The name of a weekday of `Calendar` (1 = Sunday).
    public static func weekday(_ weekday: Int, locale: Locale = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        let names = calendar.standaloneWeekdaySymbols
        return names.indices.contains(weekday - 1) ? names[weekday - 1] : ""
    }

    private static func time(hour: Int, minute: Int, calendar: Calendar, locale: Locale) -> String {
        let date = calendar.date(from: DateComponents(year: 2_001, month: 1, day: 1, hour: hour, minute: minute)) ?? Date(timeIntervalSinceReferenceDate: 0)
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }

    /// The conditions of a group: "kind is PDF and size is larger than 10 MB".
    static func conditions(_ group: RuleConditionGroup) -> String {
        let parts = group.nodes.compactMap { node -> String? in
            switch node {
            case .condition(let condition): return condition.isIncomplete || condition.isUnsupported ? nil : self.condition(condition)
            case .group(let group):
                let text = conditions(group)
                return text.isEmpty ? nil : "(" + text + ")"
            }
        }
        guard !parts.isEmpty else { return "" }
        switch group.mode {
        case .all: return parts.dropFirst().reduce(parts[0]) { loc("rules.summary.and \($0) \($1)") }
        case .any: return parts.dropFirst().reduce(parts[0]) { loc("rules.summary.or \($0) \($1)") }
        case .none: return loc("rules.summary.none \(parts.joined(separator: ", "))")
        }
    }

    /// One condition: "size is larger than 10 MB".
    public static func condition(_ condition: RuleCondition) -> String {
        let value: String = switch condition.valueKind {
        case .text where condition.subject == .fileExtension: condition.extensions.joined(separator: ", ")
        case .text, .tag: loc("rules.quoted \(condition.text.trimmingCharacters(in: .whitespacesAndNewlines))")
        case .kind: condition.kind.title
        case .size: condition.size.formatted(.number.precision(.fractionLength(0...2))) + "\u{A0}" + condition.sizeUnit.title
        case .age: condition.age.formatted() + "\u{A0}" + condition.ageUnit.title(for: condition.age)
        case .date: condition.date.formatted(date: .numeric, time: .omitted)
        case .nothing: ""
        }
        let words = [condition.subject.title, condition.comparison.title(for: condition.subject), value]
        return words.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// One action: "move to Invoices", "add tag Invoice".
    public static func action(_ action: RuleAction) -> String {
        guard !action.isUnsupported else { return loc("rules.summary.unsupported") }
        guard !action.isIncomplete else { return action.kind.title }
        let folder = action.folderPath.isEmpty ? "" : folderName(action.folderPath)
        switch action.kind {
        case .move: return loc("rules.summary.move \(folder)")
        case .copy: return loc("rules.summary.copy \(folder)")
        case .sortIntoSubfolder:
            let preset = RulePattern.subfolderPresets.first { $0.pattern == action.subfolder }
            return preset.map { loc("rules.summary.sortBy \($0.title)") } ?? loc("rules.summary.sort \(action.subfolder.displayText)")
        case .rename: return loc("rules.summary.rename")
        case .addTags: return loc("rules.summary.addTags \(action.tags.map(\.name).joined(separator: ", "))")
        case .removeTags: return loc("rules.summary.removeTags \(action.tags.map(\.name).joined(separator: ", "))")
        case .compress: return loc("rules.summary.compress")
        case .extract: return loc("rules.summary.extract")
        case .createAlias: return loc("rules.summary.createAlias \(folder)")
        case .openWith: return loc("rules.summary.open \(applicationName(action.applicationPath))")
        case .freeUpSpace: return loc("rules.summary.freeUpSpace")
        case .moveToTrash: return loc("rules.summary.moveToTrash")
        case .notify: return loc("rules.summary.notify")
        case .runShortcut: return loc("rules.summary.runShortcut \(action.shortcutName)")
        case .runShellScript: return loc("rules.summary.runShellScript")
        case .runAppleScript: return loc("rules.summary.runAppleScript")
        }
    }

    /// The name of a folder in a sentence. The standard folders of a home folder have the names
    /// Finder shows ("Schreibtisch").
    public static func folderName(_ path: String) -> String {
        let components = Location.normalizedPath(path).split(separator: "/")
        guard let name = components.last else { return "/" }
        if name == "com~apple~CloudDocs" { return loc("address.name.iCloudDrive") }
        if components.count >= 3, components[components.count - 3] == "Users" {
            switch name {
            case "Desktop": return loc("address.name.desktop")
            case "Documents": return loc("address.name.documents")
            case "Downloads": return loc("address.name.downloads")
            case "Movies": return loc("address.name.movies")
            case "Music": return loc("address.name.music")
            case "Pictures": return loc("address.name.pictures")
            default: break
            }
        }
        return FileNameCodec.display(fromPOSIX: String(name))
    }

    /// The name of an app without ".app".
    public static func applicationName(_ path: String) -> String {
        let name = folderName(path)
        return name.lowercased().hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
