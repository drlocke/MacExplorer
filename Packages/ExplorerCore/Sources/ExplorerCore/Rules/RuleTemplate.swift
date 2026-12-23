import Foundation

/// A ready-made rule of the gallery (RULE-003). Its folders are the user's own standard folders,
/// so most templates only need a look and the switch.
public enum RuleTemplate: String, Hashable, Sendable, CaseIterable, Identifiable {
    case sortPDFs, tidyModels, archiveOldDownloads, unpackArchives, screenshotsByMonth, cleanUpInstallers, leanCloud, empty

    public var id: String { rawValue }

    /// The folders the templates start from.
    public struct Folders: Hashable, Sendable {
        /// Downloads.
        public var downloads: String
        /// Documents.
        public var documents: String
        /// The desktop, where macOS saves screenshots.
        public var desktop: String
        /// Pictures.
        public var pictures: String

        /// The first cloud folder, empty without one (then the user chooses the folder).
        public var cloud: String

        /// The folders of a home folder.
        public init(homeDirectory: String, cloud: String? = nil) {
            let home = Location.normalizedPath(homeDirectory)
            downloads = home + "/Downloads"
            documents = home + "/Documents"
            desktop = home + "/Desktop"
            pictures = home + "/Pictures"
            self.cloud = cloud.map(Location.normalizedPath) ?? ""
        }
    }

    /// "Sort PDFs" …
    public var title: String {
        switch self {
        case .sortPDFs: loc("rules.template.sortPDFs.title")
        case .tidyModels: loc("rules.template.tidyModels.title")
        case .archiveOldDownloads: loc("rules.template.archiveOldDownloads.title")
        case .unpackArchives: loc("rules.template.unpackArchives.title")
        case .screenshotsByMonth: loc("rules.template.screenshotsByMonth.title")
        case .cleanUpInstallers: loc("rules.template.cleanUpInstallers.title")
        case .leanCloud: loc("rules.template.leanCloud.title")
        case .empty: loc("rules.template.empty.title")
        }
    }

    /// What the rule does, in one sentence.
    public var details: String {
        switch self {
        case .sortPDFs: loc("rules.template.sortPDFs.details")
        case .tidyModels: loc("rules.template.tidyModels.details")
        case .archiveOldDownloads: loc("rules.template.archiveOldDownloads.details")
        case .unpackArchives: loc("rules.template.unpackArchives.details")
        case .screenshotsByMonth: loc("rules.template.screenshotsByMonth.details")
        case .cleanUpInstallers: loc("rules.template.cleanUpInstallers.details")
        case .leanCloud: loc("rules.template.leanCloud.details")
        case .empty: loc("rules.template.empty.details")
        }
    }

    /// The SF Symbol of the card.
    public var symbolName: String {
        switch self {
        case .sortPDFs: "doc.richtext"
        case .tidyModels: "cube"
        case .archiveOldDownloads: "archivebox"
        case .unpackArchives: "shippingbox"
        case .screenshotsByMonth: "camera.viewfinder"
        case .cleanUpInstallers: "externaldrive.badge.minus"
        case .leanCloud: "icloud"
        case .empty: "square.dashed"
        }
    }

    /// A new rule, off, watching `folder` instead of the template's folder when given ("Create
    /// Rule for This Folder…").
    public func makeRule(folders: Folders, folder: String? = nil) -> FileRule {
        let downloads = folder ?? folders.downloads
        switch self {
        case .sortPDFs:
            return FileRule(name: title, folderPath: downloads, conditions: RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .pdf)]),
                            actions: [RuleAction(.move, folderPath: folders.documents)])
        case .tidyModels:
            return FileRule(
                name: title, folderPath: downloads, conditions: RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .model3D)]),
                actions: [
                    RuleAction(.addTags, tags: [FinderTag(name: loc("rules.template.tidyModels.tag"))]),
                    RuleAction(.sortIntoSubfolder, folderPath: [folders.documents, loc("rules.kindFolder.model3D")].joined(separator: "/"), subfolder: .month),
                ]
            )
        case .archiveOldDownloads:
            return FileRule(
                name: title, trigger: RuleTrigger(.schedule, schedule: RuleSchedule(interval: .day, hour: 12)), folderPath: downloads,
                conditions: RuleConditionGroup(mode: .all, nodes: [
                    .condition(RuleCondition(.dateLastOpened, .isOlderThan, age: 90, ageUnit: .days)),
                    .condition(RuleCondition(.kind, .isNot, kind: .folder)),
                ]),
                actions: [RuleAction(.sortIntoSubfolder, folderPath: [downloads, loc("rules.template.archiveOldDownloads.folder")].joined(separator: "/"), subfolder: .year)]
            )
        case .unpackArchives:
            return FileRule(name: title, folderPath: downloads, conditions: RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .archive)]),
                            actions: [RuleAction(.extract), RuleAction(.moveToTrash)])
        case .screenshotsByMonth:
            return FileRule(
                name: title, folderPath: folder ?? folders.desktop, conditions: RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .screenshot)]),
                actions: [RuleAction(.sortIntoSubfolder, folderPath: [folders.pictures, loc("rules.kindFolder.screenshot")].joined(separator: "/"), subfolder: .month)]
            )
        case .cleanUpInstallers:
            return FileRule(
                name: title, trigger: RuleTrigger(.schedule, schedule: RuleSchedule(interval: .week, hour: 12, weekday: 6)), folderPath: downloads,
                conditions: RuleConditionGroup(.all, [
                    RuleCondition(.kind, .is, kind: .diskImage), RuleCondition(.dateAdded, .isOlderThan, age: 14, ageUnit: .days),
                ]),
                actions: [RuleAction(.moveToTrash)]
            )
        case .leanCloud:
            return FileRule(
                name: title, trigger: RuleTrigger(.schedule, schedule: RuleSchedule(interval: .day, hour: 12)), folderPath: folder ?? folders.cloud,
                includesSubfolders: true,
                conditions: RuleConditionGroup(.all, [
                    RuleCondition(.dateLastOpened, .isOlderThan, age: 30, ageUnit: .days), RuleCondition(.kind, .isNot, kind: .folder),
                ]),
                actions: [RuleAction(.freeUpSpace)]
            )
        case .empty:
            return FileRule(folderPath: folder ?? folders.downloads, conditions: RuleConditionGroup(.all, [RuleCondition(.kind, .is, kind: .pdf)]),
                            actions: [RuleAction(.move)])
        }
    }
}
