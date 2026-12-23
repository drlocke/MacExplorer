import ExplorerCore
import ExplorerFileSystem
import ExplorerPreview
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// What a comparison tab shows.
public nonisolated enum ComparisonContent: Sendable {
    /// The items are being read.
    case loading
    /// Two folders; the pairs are in ``ComparisonModel/tree``.
    case folders
    /// Two texts with aligned lines (CMP-006).
    case text(TextComparison)
    /// Two images; the payload tells whether the files are the same byte for byte (CMP-009).
    case images(isEqual: Bool)
    /// Two other files, byte by byte (CMP-010).
    case bytes(ByteComparison)
    /// The comparison is not possible; the text says why.
    case failed(String)
}

/// The facts of one compared file for the header of its side.
public nonisolated struct ComparisonSideInfo: Hashable, Sendable {
    /// The size in bytes.
    public var size: Int64
    /// The modification date.
    public var modified: Date
    /// The text encoding ("UTF-8").
    public var encoding: String?
    /// The kind of line ending ("LF").
    public var lineEnding: String?
    /// The width and height of an image.
    public var pixelSize: CGSize?
}

/// Two loaded files.
nonisolated struct LoadedFilePair: Sendable {
    var content: ComparisonContent
    var left: ComparisonSideInfo
    var right: ComparisonSideInfo
    /// The files have the same bytes.
    var isEqual: Bool
}

/// Reads a pair of files and decides how to compare them (CMP-006, CMP-009, CMP-010).
nonisolated enum ComparisonLoading {
    /// Larger files are compared byte by byte: aligned lines of such a text help nobody.
    static let textLimit = 10_000_000

    /// With the policy `doNotMaterialize` a pair with a cloud-only file fails with `notDownloaded`.
    static func files(left: URL, right: URL, options: TextComparisonOptions, policy: DatalessIOPolicy) async throws -> LoadedFilePair {
        if isImage(left), isImage(right), let pair = try await images(left: left, right: right, policy: policy) { return pair }
        async let leftContents = FileContents.load(left, limit: textLimit, policy: policy)
        async let rightContents = FileContents.load(right, limit: textLimit, policy: policy)
        let (l, r) = try await (leftContents, rightContents)
        try Task.checkCancellation()
        var pair = LoadedFilePair(content: .loading, left: ComparisonSideInfo(size: l.size, modified: l.modified),
                                  right: ComparisonSideInfo(size: r.size, modified: r.modified), isEqual: false)
        if let leftData = l.data, let rightData = r.data,
           let leftText = await decode(leftData, attribute: l.encodingAttribute), let rightText = await decode(rightData, attribute: r.encodingAttribute) {
            let comparison = await compare(leftText.text, rightText.text, options: options)
            pair.content = .text(comparison)
            pair.left.encoding = leftText.encoding
            pair.right.encoding = rightText.encoding
            pair.left.lineEnding = comparison.lineEnding(.left)?.name
            pair.right.lineEnding = comparison.lineEnding(.right)?.name
            pair.isEqual = leftData == rightData
            return pair
        }
        let bytes = try await FileContents.compareBytes(left: left, right: right, policy: policy)
        pair.content = .bytes(bytes)
        pair.isEqual = bytes.isEqual
        return pair
    }

    /// A new comparison of the same texts with other options.
    @concurrent static func compare(_ comparison: TextComparison, options: TextComparisonOptions) async -> TextComparison {
        TextComparison(left: comparison.left, right: comparison.right, options: options)
    }

    @concurrent private static func compare(_ left: String, _ right: String, options: TextComparisonOptions) async -> TextComparison {
        TextComparison(left: left, right: right, options: options)
    }

    /// The text with its own line endings (the preview's decoder unifies them); `nil` for binary data.
    @concurrent private static func decode(_ data: Data, attribute: Data?) async -> (text: String, encoding: String)? {
        guard let decoded = TextDecoder.decode(data, attributeHint: attribute), !decoded.isBinary else { return nil }
        let markLength = switch decoded.encoding {
        case .utf8: 3
        case .utf16LittleEndian, .utf16BigEndian: 2
        case .utf32LittleEndian, .utf32BigEndian: 4
        default: 0
        }
        let body = decoded.hadByteOrderMark ? data.dropFirst(markLength) : data
        let text = decoded.encoding.stringEncoding.flatMap { String(data: body, encoding: $0) } ?? decoded.text
        return (text, decoded.encoding.displayName)
    }

    // MARK: Images

    static func isImage(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        // An SVG file is a text: its lines say more than two pictures that look alike.
        return type.conforms(to: .image) && !type.conforms(to: .svg)
    }

    private static func images(left: URL, right: URL, policy: DatalessIOPolicy) async throws -> LoadedFilePair? {
        let bytes = try await FileContents.compareBytes(left: left, right: right, rowLimit: 0, policy: policy)
        async let leftInfo = FileContents.load(left, limit: 0, policy: policy)
        async let rightInfo = FileContents.load(right, limit: 0, policy: policy)
        async let leftSize = pixelSize(of: left)
        async let rightSize = pixelSize(of: right)
        guard let leftPixels = await leftSize, let rightPixels = await rightSize else { return nil }
        let (l, r) = try await (leftInfo, rightInfo)
        return LoadedFilePair(content: .images(isEqual: bytes.isEqual),
                              left: ComparisonSideInfo(size: l.size, modified: l.modified, pixelSize: leftPixels),
                              right: ComparisonSideInfo(size: r.size, modified: r.modified, pixelSize: rightPixels), isEqual: bytes.isEqual)
    }

    /// The size of an image, `nil` when the file cannot be read as one.
    private static func pixelSize(of url: URL) async -> CGSize? {
        await withCheckedContinuation { continuation in
            DispatchQueue(label: "de.macexplorer.model.comparisonImage", qos: .userInitiated).async {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                      let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                      let width = properties[kCGImagePropertyPixelWidth] as? Double, let height = properties[kCGImagePropertyPixelHeight] as? Double else {
                    return continuation.resume(returning: nil)
                }
                let isRotated = ((properties[kCGImagePropertyOrientation] as? Int) ?? 1) > 4
                continuation.resume(returning: isRotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height))
            }
        }
    }
}
