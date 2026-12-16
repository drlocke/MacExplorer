import Foundation
import UniformTypeIdentifiers

extension AQSEvaluator {
    // MARK: - Compiled query

    /// The query with folded texts and wildcard patterns precomputed.
    indirect enum Node: Sendable {
        case all
        case nothing
        case and([Node])
        case or([Node])
        case not(Node)
        case term(CompiledTerm)
        case restriction(CompiledRestriction)

        init(_ query: SearchQuery, options: Options) {
            switch query {
            case .all: self = .all
            case .nothing: self = .nothing
            case .and(let operands): self = .and(operands.map { Node($0, options: options) })
            case .or(let operands): self = .or(operands.map { Node($0, options: options) })
            case .not(let operand): self = .not(Node(operand, options: options))
            case .term(let term): self = .term(CompiledTerm(term, options: options))
            case .restriction(let restriction): self = .restriction(CompiledRestriction(restriction, options: options))
            }
        }
    }

    struct CompiledTerm: Sendable {
        let term: SearchQuery.Term
        /// The folded term.
        let folded: String
        /// The folded term with `:` read as `/` (names are in display form).
        let foldedName: String
        let glob: Text.Glob?

        var isPhrase: Bool { term.isPhrase }

        init(_ term: SearchQuery.Term, options: Options) {
            self.term = term
            folded = Text.fold(term.text, distinguishesDiacritics: options.distinguishesDiacritics)
            foldedName = Text.fold(FileNameCodec.display(fromPOSIX: term.text), distinguishesDiacritics: options.distinguishesDiacritics)
            glob = term.hasWildcards ? Text.Glob(pattern: foldedName) : nil
        }
    }

    struct CompiledRestriction: Sendable {
        let restriction: SearchQuery.Restriction
        let foldedText: String
        let foldedWords: [String]
        let glob: Text.Glob?

        init(_ restriction: SearchQuery.Restriction, options: Options) {
            self.restriction = restriction
            if case .text(let text, _) = restriction.value {
                var value = text
                if restriction.property.keys.contains(.extension), value.hasPrefix(".") { value.removeFirst() }
                if !Set(restriction.property.keys).isDisjoint(with: [.name, .fileName, .folderName]) {
                    value = FileNameCodec.display(fromPOSIX: value)
                }
                foldedText = Text.fold(value, distinguishesDiacritics: options.distinguishesDiacritics)
                foldedWords = Text.words(of: value, distinguishesDiacritics: options.distinguishesDiacritics)
                glob = restriction.comparison == .wildcard ? Text.Glob(pattern: foldedText) : nil
            } else {
                foldedText = ""
                foldedWords = []
                glob = nil
            }
        }
    }

    // MARK: - Item values

    /// Reads the values of one item for the evaluation.
    struct ItemContext {
        let item: FileItem
        let evaluator: AQSEvaluator

        var options: Options { evaluator.options }

        /// The display name and the on-disk name in display form (for bare terms).
        var names: [String] {
            let display = item.displayName
            let onDisk = FileNameCodec.display(fromPOSIX: item.name)
            return display == onDisk ? [display] : [display, onDisk]
        }

        /// The value of `name:`: the display name, without its extension while extensions are
        /// hidden (SRCH-049).
        var nameProperty: String {
            guard !options.showsFileNameExtensions, !item.isFolderLike else { return item.displayName }
            let split = NameGenerator.split(item.displayName, isFolder: false)
            return split.base
        }

        var fullPath: String {
            if let inner = item.archivePath {
                return item.url.path(percentEncoded: false) + "/" + inner
            }
            return item.url.path(percentEncoded: false)
        }

        var parentPath: String {
            if let inner = item.archivePath {
                let parts = inner.split(separator: "/").dropLast()
                let archive = item.url.path(percentEncoded: false)
                return parts.isEmpty ? archive : archive + "/" + parts.joined(separator: "/")
            }
            return item.url.deletingLastPathComponent().path(percentEncoded: false)
        }

        var parentName: String {
            let components = parentPath.split(separator: "/")
            return components.last.map { FileNameCodec.display(fromPOSIX: String($0)) } ?? "/"
        }

        var isMailMessage: Bool {
            let ext = (item.name as NSString).pathExtension.lowercased()
            if ext == "emlx" { return true }
            if let type = item.contentType { return AQSKeywordTable.conforms(type, to: "com.apple.mail.emlx") }
            return false
        }

        func extra(_ key: PropertyKey) -> [PropertyValue] {
            guard let value = item.extra[key] else { return [] }
            switch value {
            case .none: return []
            case .strings(let strings): return strings.map { .string($0) }
            default: return [value]
            }
        }

        func date(_ value: Date?, _ key: PropertyKey) -> [PropertyValue] {
            if let value { return [.date(value)] }
            return extra(key)
        }

        func conforms(_ identifier: String) -> Bool {
            let type = item.contentType ?? UTType(filenameExtension: (item.name as NSString).pathExtension)
            guard let type else { return false }
            return AQSKeywordTable.conforms(type, to: identifier)
        }

        /// The kind-dependent primary date of Appendix C `date`.
        var primaryDate: [PropertyValue] {
            if conforms("public.image") {
                let taken = extra(.dateTaken)
                return taken.isEmpty ? date(item.dateCreated, .dateCreated) : taken
            }
            if conforms("public.movie") || conforms("public.video") {
                let created = extra(.mediaCreated)
                return created.isEmpty ? date(item.dateCreated, .dateCreated) : created
            }
            if isMailMessage || conforms("com.apple.mail.email") {
                let sent = extra(.dateSent)
                if !sent.isEmpty { return sent }
            }
            return date(item.dateModified, .dateModified)
        }

        func dimensions() -> (Int, Int)? {
            if case .dimensions(let width, let height)? = item.extra[.dimensions] { return (width, height) }
            let width = extra(.width).compactMap(AQSEvaluator.number).first
            let height = extra(.height).compactMap(AQSEvaluator.number).first
            if let width, let height { return (Int(width), Int(height)) }
            return nil
        }

        func values(_ key: PropertyKey) -> [PropertyValue] {
            switch key {
            case .name: return [.string(nameProperty)]
            case .fileName: return [.string(FileNameCodec.display(fromPOSIX: item.name))]
            case .extension:
                let ext = item.fileExtension
                return ext.isEmpty ? [] : [.string(ext)]
            case .type:
                return item.typeDescription.isEmpty ? extra(.type) : [.string(item.typeDescription)]
            case .uti:
                if let type = item.contentType { return [.string(type.identifier)] }
                return extra(.uti)
            case .contentType:
                let stored = extra(.contentType)
                if !stored.isEmpty { return stored }
                return item.contentType?.preferredMIMEType.map { [.string($0)] } ?? []
            case .size:
                guard !item.isFolderLike || options.calculatesFolderSizes else { return [] }
                return item.size.map { [.size($0)] } ?? extra(.size)
            case .sizeOnDisk:
                guard !item.isFolderLike || options.calculatesFolderSizes else { return [] }
                return item.allocatedSize.map { [.size($0)] } ?? extra(.sizeOnDisk)
            case .dateModified: return date(item.dateModified, .dateModified)
            case .dateCreated: return date(item.dateCreated, .dateCreated)
            case .dateAccessed: return date(item.dateAccessed, .dateAccessed)
            case .dateAdded: return date(item.dateAdded, .dateAdded)
            case .date: return primaryDate
            case .folderPath, .folder: return [.string(parentPath)]
            case .folderName: return [.string(parentName)]
            case .path: return [.string(fullPath)]
            case .tags: return item.tags.map { .string($0.name) } + extra(.tags)
            case .linkTarget:
                if let target = item.linkTarget { return [.string(target.path(percentEncoded: false))] }
                return extra(.linkTarget)
            case .width:
                let stored = extra(.width)
                if !stored.isEmpty { return stored }
                return dimensions().map { [.integer(Int64($0.0))] } ?? []
            case .height:
                let stored = extra(.height)
                if !stored.isEmpty { return stored }
                return dimensions().map { [.integer(Int64($0.1))] } ?? []
            case .dimensions:
                return dimensions().map { [.dimensions(width: $0.0, height: $0.1)] } ?? []
            default:
                return extra(key)
            }
        }

        func values(for keys: [PropertyKey]) -> [PropertyValue] {
            keys.flatMap { values($0) }
        }

        func strings(for keys: [PropertyKey]) -> [String] {
            values(for: keys).compactMap(AQSEvaluator.string)
        }
    }

    static func string(_ value: PropertyValue) -> String? {
        switch value {
        case .string(let text): return text.isEmpty ? nil : text
        case .integer(let number): return String(number)
        case .number(let number): return String(number)
        case .size(let size): return String(size)
        case .rating(let rating): return String(rating)
        case .bool(let flag): return flag ? "true" : "false"
        case .dimensions(let width, let height): return "\(width)x\(height)"
        case .duration(let seconds): return String(seconds)
        case .date, .strings, .none: return nil
        }
    }

    static func number(_ value: PropertyValue) -> Double? {
        switch value {
        case .integer(let number): Double(number)
        case .number(let number): number
        case .size(let size): Double(size)
        case .duration(let seconds): seconds
        case .rating(let rating): Double(rating)
        case .string(let text): Double(text.replacingOccurrences(of: ",", with: "."))
        case .bool(let flag): flag ? 1 : 0
        case .date, .strings, .dimensions, .none: nil
        }
    }

    // MARK: - Restrictions

    func evaluateRestriction(_ compiled: CompiledRestriction, _ context: ItemContext) -> Evaluation {
        let restriction = compiled.restriction
        let matched: Bool
        var matchedIn: MatchedIn = .property
        switch restriction.property {
        case .unavailable:
            matched = false
        case .content:
            guard case .text(let text, let isPhrase) = restriction.value, let contentMatcher else { return .noMatch }
            matched = contentMatcher(context.item, ContentQuery(text: text, isPhrase: isPhrase, comparison: restriction.comparison))
            matchedIn = .contents
        case .store:
            guard case .store(let store) = restriction.value else { return .noMatch }
            let isMail = context.isMailMessage
            let positive: Bool
            switch store {
            case .files: positive = !isMail
            case .mail: positive = isMail
            case .unavailable: positive = false
            }
            matched = restriction.comparison == .notEqual ? (store != .unavailable && !positive) : positive
        case .spotlightAttribute(let name):
            matched = compare(context.extra(PropertyKey(name)), compiled)
        case .properties(let keys, let type):
            if keys.contains(.tags) || keys.contains(.keywords) { matchedIn = .tags }
            if Set(keys).isSubset(of: [.name, .fileName]) { matchedIn = .name }
            matched = evaluateCatalog(keys: keys, type: type, compiled, context)
        }
        return matched ? Evaluation(matches: true, isFuzzy: false, matchedIn: [matchedIn]) : .noMatch
    }

    func evaluateCatalog(keys: [PropertyKey], type: AQSKeywordTable.ValueType, _ compiled: CompiledRestriction, _ context: ItemContext) -> Bool {
        let restriction = compiled.restriction
        switch restriction.value {
        case .kind(let kind):
            let kinds = kindResolver(context.item)
            switch restriction.comparison {
            case .equal, .wordStartsWith, .wordEqual, .contains, .startsWith: return kinds.contains(kind)
            case .notEqual, .notContains: return !kinds.contains(kind)
            default: return false
            }
        case .orientation(let orientation):
            guard let (width, height) = context.dimensions(), width != height else { return false }
            let isLandscape = width > height
            let positive = orientation == .landscape ? isLandscape : !isLandscape
            return restriction.comparison == .notEqual ? !positive : positive
        case .unrated:
            let ratings = context.values(for: keys).compactMap(AQSEvaluator.number)
            let unrated = ratings.allSatisfy { $0 == 0 }
            return restriction.comparison == .notEqual ? !unrated : unrated
        case .text where keys.contains(.type):
            return matchesType(compiled, context)
        case .text where keys.contains(.uti):
            return matchesUTI(compiled, context)
        case .text where (keys.contains(.folderPath) || keys.contains(.folder)) && restriction.comparison == .wordStartsWith:
            let path = Text.fold(context.parentPath + "/", distinguishesDiacritics: options.distinguishesDiacritics)
            let value = compiled.foldedText.hasPrefix("/") ? compiled.foldedText : "/" + compiled.foldedText
            return path.contains(value)
        case .text where keys == [.path] && (restriction.comparison == .wordStartsWith || restriction.comparison == .equal):
            let path = Text.fold(context.fullPath, distinguishesDiacritics: options.distinguishesDiacritics)
            if compiled.foldedText.hasPrefix("/") {
                var root = compiled.foldedText
                if root.count > 1, root.hasSuffix("/") { root.removeLast() }
                if restriction.comparison == .equal { return path == root }
                return path == root || path.hasPrefix(root == "/" ? "/" : root + "/")
            }
            return restriction.comparison == .equal ? path == compiled.foldedText : path.contains(compiled.foldedText)
        default:
            var values = context.values(for: keys)
            if keys.contains(.extension), case .text = restriction.value {
                values = values.map { value in
                    if case .string(let text) = value, text.hasPrefix(".") { return .string(String(text.dropFirst())) }
                    return value
                }
                // `ext:pdf` compares the whole extension (SRCH-050).
                if restriction.comparison == .wordStartsWith {
                    return compare(values, compiled, overriding: .equal)
                }
            }
            return compare(values, compiled)
        }
    }

    func matchesType(_ compiled: CompiledRestriction, _ context: ItemContext) -> Bool {
        let restriction = compiled.restriction
        let positiveComparison: SearchQuery.Operator = restriction.comparison == .notEqual ? .equal : (restriction.comparison == .notContains ? .contains : restriction.comparison)
        var value = compiled.foldedText
        if value.hasPrefix(".") { value.removeFirst() }
        let ext = Text.fold(context.item.fileExtension, distinguishesDiacritics: options.distinguishesDiacritics)
        var positive = false
        if !ext.isEmpty, ext == value { positive = true }
        if !positive, let type = context.item.contentType ?? UTType(filenameExtension: context.item.fileExtension) {
            if Text.fold(type.identifier, distinguishesDiacritics: true) == value || AQSKeywordTable.conforms(type, to: value) {
                positive = true
            }
        }
        if !positive {
            positive = compare(context.values(.type), compiled, overriding: positiveComparison)
        }
        return (restriction.comparison == .notEqual || restriction.comparison == .notContains) ? !positive : positive
    }

    func matchesUTI(_ compiled: CompiledRestriction, _ context: ItemContext) -> Bool {
        let restriction = compiled.restriction
        guard let type = context.item.contentType ?? UTType(filenameExtension: context.item.fileExtension) else {
            return restriction.comparison == .notEqual ? false : compare(context.values(.uti), compiled)
        }
        guard case .text(let text, _) = restriction.value else { return false }
        let positive: Bool
        switch restriction.comparison {
        case .equal, .notEqual, .wordStartsWith, .wordEqual:
            positive = type.identifier.caseInsensitiveCompare(text) == .orderedSame || AQSKeywordTable.conforms(type, to: text)
        default:
            positive = compare([.string(type.identifier)], compiled)
        }
        return restriction.comparison == .notEqual ? !positive : positive
    }

    // MARK: - Generic comparison

    func compare(_ values: [PropertyValue], _ compiled: CompiledRestriction, overriding: SearchQuery.Operator? = nil) -> Bool {
        let restriction = compiled.restriction
        let comparison = overriding ?? restriction.comparison
        switch restriction.value {
        case .empty:
            let present = values.contains { value in
                if case .string(let text) = value { return !text.isEmpty }
                return !value.isNone
            }
            return comparison == .notEqual ? present : !present
        case .text:
            let strings = values.compactMap(AQSEvaluator.string)
            guard !strings.isEmpty else { return false }
            switch comparison {
            case .notEqual:
                return !strings.contains { matchesText($0, compiled, .equal) }
            case .notContains:
                return !strings.contains { matchesText($0, compiled, .contains) }
            default:
                return strings.contains { matchesText($0, compiled, comparison) }
            }
        case .number(let range):
            let numbers = values.compactMap(AQSEvaluator.number)
            guard !numbers.isEmpty else { return false }
            if comparison == .notEqual { return !numbers.contains { range.contains($0) } }
            return numbers.contains { Self.compare($0, range, comparison) }
        case .date(let range):
            let dates = values.compactMap { value -> Date? in
                if case .date(let date) = value { return date }
                return nil
            }
            guard !dates.isEmpty else { return false }
            if comparison == .notEqual { return !dates.contains { range.contains($0) } }
            return dates.contains { Self.compare($0, range, comparison) }
        case .bool(let flag):
            let flags = values.compactMap { value -> Bool? in
                switch value {
                case .bool(let stored): return stored
                case .string(let text): return AQSKeywordTable.boolValue(text, language: .english)
                case .integer(let number): return number != 0
                default: return nil
                }
            }
            guard !flags.isEmpty else { return false }
            return comparison == .notEqual ? !flags.contains(flag) : flags.contains(flag)
        case .dimensions(let width, let height):
            let pairs = values.compactMap { value -> (Int, Int)? in
                if case .dimensions(let w, let h) = value { return (w, h) }
                return nil
            }
            guard !pairs.isEmpty else { return false }
            let positive = pairs.contains { $0.0 == width && $0.1 == height }
            return comparison == .notEqual ? !positive : positive
        case .kind, .orientation, .store, .unrated:
            return false
        }
    }

    func matchesText(_ text: String, _ compiled: CompiledRestriction, _ comparison: SearchQuery.Operator) -> Bool {
        let folded = Text.fold(text, distinguishesDiacritics: options.distinguishesDiacritics)
        let value = compiled.foldedText
        switch comparison {
        case .equal: return folded == value
        case .notEqual: return folded != value
        case .less: return folded < value
        case .lessOrEqual: return folded <= value
        case .greater: return folded > value
        case .greaterOrEqual: return folded >= value
        case .startsWith: return folded.hasPrefix(value)
        case .endsWith: return folded.hasSuffix(value)
        case .contains: return folded.contains(value)
        case .notContains: return !folded.contains(value)
        case .wildcard: return (compiled.glob ?? Text.Glob(pattern: value)).matches(folded)
        case .wordEqual: return Text.hasWordSequence(text, compiled.foldedWords, distinguishesDiacritics: options.distinguishesDiacritics)
        case .wordStartsWith: return Text.hasWordPrefix(text, value, distinguishesDiacritics: options.distinguishesDiacritics)
        }
    }

    static func compare(_ value: Double, _ range: SearchQuery.NumericRange, _ comparison: SearchQuery.Operator) -> Bool {
        switch comparison {
        case .less: return value < range.lower
        case .lessOrEqual: return range.upperIsInclusive ? value <= range.upper : value < range.upper
        case .greater: return range.upperIsInclusive ? value > range.upper : value >= range.upper
        case .greaterOrEqual: return value >= range.lower
        case .notEqual: return !range.contains(value)
        default: return range.contains(value)
        }
    }

    static func compare(_ date: Date, _ range: SearchQuery.DateRange, _ comparison: SearchQuery.Operator) -> Bool {
        switch comparison {
        case .less: return date < range.start
        case .lessOrEqual: return date < range.end
        case .greater: return date >= range.end
        case .greaterOrEqual: return date >= range.start
        case .notEqual: return !range.contains(date)
        default: return range.contains(date)
        }
    }
}
