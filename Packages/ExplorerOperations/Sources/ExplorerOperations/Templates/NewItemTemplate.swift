import ExplorerCore
import Foundation

/// One entry of the New ▸ submenu below Folder, Alias and Symbolic Link (OPS-096, OPS-097,
/// OPS-098, D-44): a built-in document type or a user template from the Templates folder.
public struct NewItemTemplate: Hashable, Sendable, Identifiable {
    /// The built-in templates of D-44 plus the Office documents of OPS-096 (Folder, Alias and
    /// Symbolic Link are separate commands).
    public enum BuiltIn: String, Hashable, Codable, Sendable, CaseIterable {
        /// An empty `.txt` file.
        case textDocument
        /// A minimal RTF document that `NSAttributedString` reads.
        case richTextDocument
        /// An empty Markdown file.
        case markdownDocument
        /// A valid 1 × 1 white 24-bit BMP.
        case bitmapImage
        /// The 22-byte empty ZIP (end of central directory record only).
        case compressedFolder
        /// A blank Word document (only when Microsoft Word is installed).
        case wordDocument
        /// A blank Excel workbook with one empty sheet (only when Microsoft Excel is installed).
        case excelWorksheet
        /// A blank PowerPoint presentation (only when Microsoft PowerPoint is installed).
        case powerPointPresentation

        /// The file name extension of the created file.
        public var pathExtension: String {
            switch self {
            case .textDocument: "txt"
            case .richTextDocument: "rtf"
            case .markdownDocument: "md"
            case .bitmapImage: "bmp"
            case .compressedFolder: "zip"
            case .wordDocument: "docx"
            case .excelWorksheet: "xlsx"
            case .powerPointPresentation: "pptx"
            }
        }

        /// The bundle identifier of the app the entry needs (`nil`: always offered).
        public var requiredApplication: String? {
            switch self {
            case .wordDocument: "com.microsoft.Word"
            case .excelWorksheet: "com.microsoft.Excel"
            case .powerPointPresentation: "com.microsoft.Powerpoint"
            case .textDocument, .richTextDocument, .markdownDocument, .bitmapImage, .compressedFolder: nil
            }
        }

        /// The menu title ("Text Document" / „Textdokument“).
        public var menuTitle: String {
            switch self {
            case .textDocument: loc("template.textDocument.title")
            case .richTextDocument: loc("template.richTextDocument.title")
            case .markdownDocument: loc("template.markdownDocument.title")
            case .bitmapImage: loc("template.bitmapImage.title")
            case .compressedFolder: loc("template.compressedFolder.title")
            case .wordDocument: loc("template.wordDocument.title")
            case .excelWorksheet: loc("template.excelWorksheet.title")
            case .powerPointPresentation: loc("template.powerPointPresentation.title")
            }
        }

        /// The base name of a new item ("New Text Document" / „Neues Textdokument“, OPS-097).
        public var defaultBaseName: String {
            switch self {
            case .textDocument: loc("template.textDocument.newName")
            case .richTextDocument: loc("template.richTextDocument.newName")
            case .markdownDocument: loc("template.markdownDocument.newName")
            case .bitmapImage: loc("template.bitmapImage.newName")
            case .compressedFolder: loc("template.compressedFolder.newName")
            case .wordDocument: loc("template.wordDocument.newName")
            case .excelWorksheet: loc("template.excelWorksheet.newName")
            case .powerPointPresentation: loc("template.powerPointPresentation.newName")
            }
        }

        /// The command of the entry (Appendix A); Markdown and the Office documents use
        /// `file.newFromTemplate`.
        public var commandID: CommandID {
            switch self {
            case .textDocument: .fileNewTextDocument
            case .richTextDocument: .fileNewRichTextDocument
            case .bitmapImage: .fileNewBitmapImage
            case .compressedFolder: .fileNewCompressedFolder
            case .markdownDocument, .wordDocument, .excelWorksheet, .powerPointPresentation: .fileNewFromTemplate
            }
        }

        /// The bytes of a new file (for jobs that write given contents, such as the engine's
        /// document job). The Office packages are generated through a private temporary file.
        /// Blocking; call it off the main actor.
        public func contents() throws -> Data {
            switch self {
            case .textDocument, .markdownDocument: return Data()
            case .richTextDocument: return Data(TemplateContents.minimalRTF.utf8)
            case .bitmapImage: return TemplateContents.whiteBitmap
            case .compressedFolder: return ZipFormat.emptyArchive
            case .wordDocument, .excelWorksheet, .powerPointPresentation:
                let folder = FileManager().temporaryDirectory.appending(component: "de.macexplorer.templates-\(UUID().uuidString)", directoryHint: .isDirectory) // posix-name: generated folder name
                try WriterPOSIX.makeDirectories(folder)
                defer { WriterPOSIX.removeTree(folder) }
                let file = folder.appending(component: "blank." + pathExtension) // posix-name: literal and extension
                try write(to: file)
                return try WriterPOSIX.readFile(file)
            }
        }

        /// Writes a new file with the template's contents at `url` (which must not exist).
        func write(to url: URL) throws {
            switch self {
            case .textDocument, .markdownDocument: try WriterPOSIX.writeNewFile(url, data: Data())
            case .richTextDocument: try WriterPOSIX.writeNewFile(url, data: Data(TemplateContents.minimalRTF.utf8))
            case .bitmapImage: try WriterPOSIX.writeNewFile(url, data: TemplateContents.whiteBitmap)
            case .compressedFolder: try WriterPOSIX.writeNewFile(url, data: ZipFormat.emptyArchive)
            case .wordDocument: try OfficeTemplates.write(.word, to: url)
            case .excelWorksheet: try OfficeTemplates.write(.excel, to: url)
            case .powerPointPresentation: try OfficeTemplates.write(.powerPoint, to: url)
            }
        }
    }

    /// Where the template comes from.
    public enum Source: Hashable, Sendable {
        case builtIn(BuiltIn)
        /// A file or folder in the Templates folder (OPS-098).
        case user(URL)
    }

    /// A stable identifier ("builtIn.textDocument", "user.Invoice.docx").
    public var id: String
    public var source: Source
    /// The title in New ▸ (user templates: the name without extension).
    public var menuTitle: String
    /// The display name of a new item before numbering ("New Text Document.txt", "Invoice.docx").
    public var defaultName: String
    /// Whether the created item is a folder (folder templates are copied recursively).
    public var isFolder: Bool

    public init(id: String, source: Source, menuTitle: String, defaultName: String, isFolder: Bool) {
        self.id = id
        self.source = source
        self.menuTitle = menuTitle
        self.defaultName = defaultName
        self.isFolder = isFolder
    }

    /// The template of a built-in type with the names in the current language.
    public static func builtIn(_ type: BuiltIn) -> NewItemTemplate {
        NewItemTemplate(id: "builtIn.\(type.rawValue)", source: .builtIn(type), menuTitle: type.menuTitle,
                        defaultName: type.defaultBaseName + "." + type.pathExtension, isFolder: false)
    }

    /// The template of an item in the Templates folder: shown by its name without extension,
    /// created under its full name (OPS-098).
    public static func user(_ url: URL, isFolder: Bool) -> NewItemTemplate {
        let name = FileNameCodec.displayName(of: url)
        let title = isFolder ? name : NameGenerator.split(name, isFolder: false).base
        return NewItemTemplate(id: "user.\(url.lastPathComponent)", source: .user(url), menuTitle: title, defaultName: name, isFolder: isFolder)
    }

    /// The command of the entry: the built-in's own command, `file.newFromTemplate` otherwise.
    public var commandID: CommandID {
        if case .builtIn(let type) = source { return type.commandID }
        return .fileNewFromTemplate
    }

    /// The range of the base name in ``defaultName`` that rename mode selects (without the
    /// extension; the whole name for folders).
    public var baseNameLength: Int {
        isFolder ? defaultName.count : NameGenerator.split(defaultName, isFolder: false).base.count
    }
}

/// The fixed contents of the built-in templates.
enum TemplateContents {
    /// A minimal RTF document (Helvetica 12 pt, no text).
    static let minimalRTF = "{\\rtf1\\ansi\\ansicpg1252\\deff0{\\fonttbl{\\f0\\fswiss\\fcharset0 Helvetica;}}\\f0\\fs24 }\n"

    /// A 1 × 1 white 24-bit BMP (BITMAPFILEHEADER + BITMAPINFOHEADER + one padded row): 58 bytes.
    static let whiteBitmap: Data = {
        func le16(_ value: UInt16) -> [UInt8] { [UInt8(value & 0xFF), UInt8(value >> 8)] }
        func le32(_ value: UInt32) -> [UInt8] { (0..<4).map { UInt8((value >> (8 * UInt32($0))) & 0xFF) } }
        let pixelRow: [UInt8] = [0xFF, 0xFF, 0xFF, 0x00]
        let headerLength: UInt32 = 14 + 40
        var bytes: [UInt8] = [0x42, 0x4D]
        bytes += le32(headerLength + UInt32(pixelRow.count)) + le16(0) + le16(0) + le32(headerLength)
        bytes += le32(40) + le32(1) + le32(1) + le16(1) + le16(24) + le32(0) + le32(UInt32(pixelRow.count))
        bytes += le32(2_835) + le32(2_835) + le32(0) + le32(0)
        bytes += pixelRow
        return Data(bytes)
    }()
}
