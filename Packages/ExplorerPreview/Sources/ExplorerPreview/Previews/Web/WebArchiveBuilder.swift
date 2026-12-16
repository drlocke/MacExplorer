import Foundation

/// Builds Safari web archives (`application/x-webarchive`) for the sandboxed web view: MHT
/// files (RFC 2557), mails with inline images and `.webarchive` files are all shown this way
/// (PANE-086, PANE-089).
///
/// The URLs of the archive's own resources are rewritten to the `x-preview-resource:` scheme,
/// so the resources load from the archive while the content rules still block every
/// `http(s):` and `file:` request.
public enum WebArchiveBuilder {
    /// The scheme of rewritten resource URLs.
    public static let resourceScheme = "x-preview-resource"

    /// One resource of an archive.
    public struct Resource: Sendable, Hashable {
        public var url: String
        public var mimeType: String
        public var data: Data
        public var textEncoding: String?

        public init(url: String, mimeType: String, data: Data, textEncoding: String? = nil) {
            self.url = url
            self.mimeType = mimeType
            self.data = data
            self.textEncoding = textEncoding
        }
    }

    /// The property list data of a web archive whose main resource is `main`.
    public static func archive(main: Resource, subresources: [Resource]) throws -> Data {
        var mainText = MIMEParser.decodeText(main.data, charset: main.textEncoding)
        var rewritten: [[String: Any]] = []
        for (index, resource) in subresources.enumerated() {
            let name = resource.url.split(separator: "/").last.map(String.init)?.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "resource"
            let newURL = "\(resourceScheme):/\(index)/\(name)"
            for variant in variants(of: resource.url) where !variant.isEmpty {
                mainText = mainText.replacingOccurrences(of: "\"\(variant)\"", with: "\"\(newURL)\"")
                mainText = mainText.replacingOccurrences(of: "'\(variant)'", with: "'\(newURL)'")
                mainText = mainText.replacingOccurrences(of: "(\(variant))", with: "(\(newURL))")
            }
            var dictionary: [String: Any] = [
                "WebResourceURL": newURL, "WebResourceMIMEType": resource.mimeType, "WebResourceData": resource.data,
            ]
            if let encoding = resource.textEncoding { dictionary["WebResourceTextEncodingName"] = encoding }
            rewritten.append(dictionary)
        }
        let mainDictionary: [String: Any] = [
            "WebResourceURL": main.url, "WebResourceMIMEType": main.mimeType, "WebResourceData": Data(mainText.utf8),
            "WebResourceTextEncodingName": "UTF-8", "WebResourceFrameName": "",
        ]
        let plist: [String: Any] = ["WebMainResource": mainDictionary, "WebSubresources": rewritten]
        return try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)
    }

    /// The spellings under which a resource may be referenced (`cid:x`, the full URL, the last
    /// path component).
    static func variants(of url: String) -> [String] {
        var result = [url]
        if url.hasPrefix("cid:") { result.append(String(url.dropFirst(4))) }
        if let decoded = url.removingPercentEncoding, decoded != url { result.append(decoded) }
        return result
    }

    /// Converts an MHT/MHTML file (RFC 2557 `multipart/related`) into a web archive.
    public static func archive(fromMHT data: Data, baseURL: URL) throws -> Data {
        let message = MIMEParser.parse(data)
        let leaves = message.leaves
        guard !leaves.isEmpty else { throw ArchiveError.empty }
        let startID = message.parameters["start"]?.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        let mainIndex = leaves.firstIndex { startID != nil && $0.contentID == startID }
            ?? leaves.firstIndex { $0.contentType == "text/html" }
            ?? 0
        let mainPart = leaves[mainIndex]
        let main = Resource(url: mainPart.contentLocation ?? baseURL.absoluteString, mimeType: mainPart.contentType,
                            data: mainPart.body, textEncoding: mainPart.parameters["charset"])
        var resources: [Resource] = []
        for (index, part) in leaves.enumerated() where index != mainIndex {
            if let location = part.contentLocation { resources.append(Resource(url: location, mimeType: part.contentType, data: part.body, textEncoding: part.parameters["charset"])) }
            if let identifier = part.contentID { resources.append(Resource(url: "cid:\(identifier)", mimeType: part.contentType, data: part.body, textEncoding: part.parameters["charset"])) }
        }
        return try archive(main: main, subresources: resources)
    }

    /// Rewrites a `.webarchive` so its subresources load from the archive under the content
    /// rules; subframe archives are dropped.
    public static func sanitizedArchive(_ data: Data) throws -> Data {
        guard let plist = try PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let main = plist["WebMainResource"] as? [String: Any], let mainData = main["WebResourceData"] as? Data else { throw ArchiveError.empty }
        let mainResource = Resource(url: main["WebResourceURL"] as? String ?? "about:blank", mimeType: main["WebResourceMIMEType"] as? String ?? "text/html",
                                    data: mainData, textEncoding: main["WebResourceTextEncodingName"] as? String)
        let subresources = (plist["WebSubresources"] as? [[String: Any]] ?? []).compactMap { dictionary -> Resource? in
            guard let url = dictionary["WebResourceURL"] as? String, let data = dictionary["WebResourceData"] as? Data else { return nil }
            return Resource(url: url, mimeType: dictionary["WebResourceMIMEType"] as? String ?? "application/octet-stream", data: data,
                            textEncoding: dictionary["WebResourceTextEncodingName"] as? String)
        }
        return try archive(main: mainResource, subresources: subresources)
    }

    enum ArchiveError: Error {
        case empty
    }
}
