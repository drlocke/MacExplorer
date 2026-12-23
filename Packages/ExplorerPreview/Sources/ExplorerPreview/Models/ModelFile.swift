import ExplorerCore
import Foundation

/// The 3D model formats MacExplorer reads itself (VIEW-159, PANE-092). macOS 27 has no reader for
/// 3MF, and its Quick Look thumbnail of an STL file is a flat grey front view.
enum ModelFile: Sendable, Hashable {
    case stl
    case threeMF

    /// The format by the file name extension; the types are not declared on every Mac, and a
    /// slicer may declare 3MF as plain data.
    init?(fileExtension: String) {
        switch fileExtension.lowercased() {
        case "stl": self = .stl
        case "3mf": self = .threeMF
        default: return nil
        }
    }

    init?(url: URL) { self.init(fileExtension: url.pathExtension) }

    /// Reads the triangles (blocking; run it on a ``BlockingWorkQueue``). Throws
    /// ``ModelFileError``, or ``ExplorerError`` when the file cannot be read or the work was
    /// cancelled.
    func geometry(of url: URL, limits: ModelLimits = .standard, flag: BlockingWorkQueue.CancellationFlag? = nil) throws -> ModelGeometry {
        switch self {
        case .threeMF:
            return try ThreeMFPackage(url: url, limits: limits, flag: flag).geometry()
        case .stl:
            let size = FileProbe.fileSize(url) ?? 0
            guard size <= Int64(limits.fileSize) else { throw ModelFileError.tooComplex }
            let data = try FileProbe.readAll(of: url, maximumLength: Int(size), cancellation: flag)
            return try STLParser.parse(data, limits: limits, flag: flag)
        }
    }
}
