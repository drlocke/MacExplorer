import Darwin
import ExplorerCore
import Foundation
import Synchronization

/// The Pages, Numbers and Keynote entries of New ▸ (OPS-096, OPS-097): offered only while the
/// app is installed (the injected ``ApplicationLookup``, `com.apple.iWork.*`), and created as a
/// copy of the app's own blank template, so the new document is exactly what the app itself
/// starts from and MacExplorer ships no iWork files. An installed app without a blank template
/// in its bundle offers no entry.
///
/// The entries are ``NewItemTemplate`` values whose source is the template inside the app
/// bundle (``NewItemTemplate/Source/user(_:)``: copied like a template of the Templates folder,
/// files and packages alike) and whose name is "New Pages Document.pages" /
/// „Neues Pages-Dokument.pages“.
public enum ApplicationDocumentTemplate: String, Hashable, Sendable, CaseIterable {
    case pagesDocument
    case numbersSpreadsheet
    case keynotePresentation

    /// The bundle identifier of the app.
    public var bundleIdentifier: String {
        switch self {
        case .pagesDocument: "com.apple.iWork.Pages"
        case .numbersSpreadsheet: "com.apple.iWork.Numbers"
        case .keynotePresentation: "com.apple.iWork.Keynote"
        }
    }

    /// The file name extension of the created document.
    public var pathExtension: String {
        switch self {
        case .pagesDocument: "pages"
        case .numbersSpreadsheet: "numbers"
        case .keynotePresentation: "key"
        }
    }

    /// The extensions of the app's bundled templates and themes.
    var templateExtensions: Set<String> {
        switch self {
        case .pagesDocument: ["template"]
        case .numbersSpreadsheet: ["nmbtemplate"]
        case .keynotePresentation: ["kth"]
        }
    }

    /// The names of the blank template, best first (compared without extension, ignoring case).
    var blankNames: [String] {
        switch self {
        case .pagesDocument, .numbersSpreadsheet: ["Blank", "Blank Portrait"]
        case .keynotePresentation: ["Basic White", "White", "Blank"]
        }
    }

    /// The menu title ("Pages Document" / „Pages-Dokument“).
    public var menuTitle: String {
        switch self {
        case .pagesDocument: loc("template.pagesDocument.title")
        case .numbersSpreadsheet: loc("template.numbersSpreadsheet.title")
        case .keynotePresentation: loc("template.keynotePresentation.title")
        }
    }

    /// The base name of a new document ("New Pages Document" / „Neues Pages-Dokument“, OPS-097).
    public var defaultBaseName: String {
        switch self {
        case .pagesDocument: loc("template.pagesDocument.newName")
        case .numbersSpreadsheet: loc("template.numbersSpreadsheet.newName")
        case .keynotePresentation: loc("template.keynotePresentation.newName")
        }
    }

    /// The New ▸ entry that copies `blank` (names in the current language).
    public func template(copying blank: URL) -> NewItemTemplate {
        NewItemTemplate(id: "app.\(rawValue)", source: .user(blank), menuTitle: menuTitle,
                               defaultName: defaultBaseName + "." + pathExtension, isFolder: false)
    }

    /// A template name for matching: lower case, letters and digits only, without a leading
    /// sort prefix ("01_BasicWhite" and "Basic White" both become "basicwhite").
    static func comparableName(_ name: String) -> String {
        let letters = name.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }
        return String(String.UnicodeScalarView(letters.drop { CharacterSet.decimalDigits.contains($0) }))
    }

    /// The folders of an app bundle that hold its templates and themes.
    static let templateFolderNames = ["Templates", "Themes"]

    /// The blank template inside the app at `application`, `nil` when the bundle has none.
    /// Looks in `Contents/Resources/Templates` and `…/Themes` and their subfolders (two levels).
    /// Blocking; call it off the main actor.
    public func blankTemplate(inApplication application: URL) -> URL? {
        let resources = application.appending(components: "Contents", "Resources", directoryHint: .isDirectory)
        var candidates: [URL] = []
        for folder in Self.templateFolderNames {
            collect(in: resources.appending(component: folder, directoryHint: .isDirectory), depth: 2, into: &candidates) // posix-name: fixed folder name
        }
        let wanted = blankNames.map(Self.comparableName)
        let ranked = candidates.compactMap { url -> (rank: Int, url: URL)? in
            let name = Self.comparableName(url.deletingPathExtension().lastPathComponent)
            guard let rank = wanted.firstIndex(of: name) else { return nil }
            return (rank, url)
        }
        return ranked.min { lhs, rhs in lhs.rank == rhs.rank ? lhs.url.path < rhs.url.path : lhs.rank < rhs.rank }?.url
    }

    /// Adds the templates in `folder` (packages are not entered; other folders `depth` levels).
    private func collect(in folder: URL, depth: Int, into candidates: inout [URL]) {
        guard depth > 0, let names = try? FileManager().contentsOfDirectory(atPath: folder.path) else { return }
        for name in names.sorted() where !name.hasPrefix(".") {
            let url = folder.appending(component: name) // posix-name: readdir name
            if templateExtensions.contains((name as NSString).pathExtension.lowercased()) {
                candidates.append(url)
            } else if let info = try? WriterPOSIX.status(url), WriterPOSIX.isDirectory(info) {
                collect(in: url, depth: depth - 1, into: &candidates)
            }
        }
    }
}

/// Remembers the blank template found in each app bundle (the bundle is searched once per
/// version of the app, not every time New ▸ opens).
final class BlankTemplateCache: Sendable {
    private struct Key: Hashable {
        var template: ApplicationDocumentTemplate
        var application: String
        var modification: Int64
    }

    private let found = Mutex<[Key: URL?]>([:])

    func blankTemplate(_ template: ApplicationDocumentTemplate, inApplication application: URL) -> URL? {
        let modification = (try? WriterPOSIX.status(application)).map { Int64($0.st_mtimespec.tv_sec) } ?? 0
        let key = Key(template: template, application: application.path, modification: modification)
        if let cached = found.withLock({ $0[key] }) { return cached }
        let blank = template.blankTemplate(inApplication: application)
        found.withLock { $0[key] = .some(blank) }
        return blank
    }
}
