import ExplorerCore
import Foundation
import simd

/// Reads 3MF files: a ZIP package with one XML model part, or several with the Production
/// Extension that Bambu Studio and OrcaSlicer use.
///
/// Supported are units, meshes, components with transforms, multiple build items and the picture
/// a slicer stored in the package. Colours, materials and the slicers' own settings are not read.
struct ThreeMFPackage {
    private static let maximumRelationshipSize = 1 << 20
    private static let maximumPictureSize = 32 << 20
    private static let defaultModelPath = "3D/3dmodel.model"

    private let archive: EmbeddedZip
    private let limits: ModelLimits
    private let flag: BlockingWorkQueue.CancellationFlag?
    private let modelPath: String
    private let picturePaths: [String]

    /// Opens the package and reads its relationships (blocking).
    init(url: URL, limits: ModelLimits = .standard, flag: BlockingWorkQueue.CancellationFlag? = nil) throws {
        do {
            archive = try EmbeddedZip(url: url)
        } catch is EmbeddedZip.ReaderError {
            throw ModelFileError.damaged
        } catch is ZipFormat.FormatError {
            throw ModelFileError.damaged
        }
        self.limits = limits
        self.flag = flag
        var model: String?
        var pictures: [String] = []
        if let data = archive.data(at: "_rels/.rels", maximumSize: Self.maximumRelationshipSize) {
            try data.withUnsafeBytes { raw in
                var scanner = ModelXMLScanner(raw.bindMemory(to: UInt8.self))
                while let event = try scanner.next() {
                    guard event == .start, scanner.isElement("Relationship"), let type = scanner.string("Type"),
                          let target = scanner.string("Target") else { continue }
                    if type.hasSuffix("/3dmodel"), model == nil { model = Self.partName(target) }
                    if type.hasSuffix("/metadata/thumbnail"), pictures.count < 8 { pictures.append(Self.partName(target)) }
                }
            }
        }
        modelPath = model ?? Self.defaultModelPath
        picturePaths = pictures + ["Metadata/thumbnail.png", "Metadata/plate_1.png", "Thumbnails/thumbnail.png"]
    }

    /// The bytes of the picture stored in the package, `nil` when there is none.
    func pictureData() -> Data? {
        for path in picturePaths {
            if let data = archive.data(at: path, maximumSize: Self.maximumPictureSize) { return data }
        }
        return nil
    }

    private static func partName(_ target: String) -> String {
        String((target.removingPercentEncoding ?? target).drop { $0 == "/" })
    }

    // MARK: - Geometry

    private struct Placement {
        var object: UInt32
        /// The model part of the object; `nil` for the part the placement is in.
        var path: String?
        var transform: simd_double4x4
    }

    private struct Object {
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        var components: [Placement] = []
        /// Bambu Studio and OrcaSlicer store modifiers and negative volumes as type "other".
        var isPrinted = true
    }

    private struct Part {
        var millimetersPerUnit = 1.0
        var objects: [UInt32: Object] = [:]
        var objectOrder: [UInt32] = []
        var items: [Placement] = []
    }

    /// Reads all placed objects, in millimetres.
    func geometry() throws -> ModelGeometry {
        var loader = Loader(package: self)
        let root = try loader.part(modelPath)
        var items = root.items
        if items.isEmpty {
            // Without a build list, show the objects that no other object uses.
            let used = Set(root.objects.values.flatMap { $0.components.filter { $0.path == nil }.map(\.object) })
            items = root.objectOrder.filter { !used.contains($0) }.map { Placement(object: $0, path: nil, transform: matrix_identity_double4x4) }
        }
        let unit = root.millimetersPerUnit
        let scale = simd_double4x4(diagonal: SIMD4(unit, unit, unit, 1))
        var objects = 0
        for item in items {
            let before = loader.indices.count
            try loader.place(item, in: modelPath, parent: scale, depth: 0)
            if loader.indices.count > before { objects += 1 }
        }
        var geometry = ModelGeometry(positions: loader.positions, indices: loader.indices, upAxis: .z,
                                     facts: ModelFacts(millimeters: nil, triangleCount: loader.indices.count / 3, objectCount: objects))
        guard let box = geometry.boundingBox() else { throw ModelFileError.empty }
        geometry.facts.millimeters = SIMD3<Double>(box.maximum) - SIMD3<Double>(box.minimum)
        return geometry
    }

    /// Loads the model parts on demand and collects the placed triangles.
    private struct Loader {
        let package: ThreeMFPackage
        var positions: [SIMD3<Float>] = []
        var indices: [UInt32] = []
        private var parts: [String: Part] = [:]
        private var xmlBudget: Int
        private var placements = 0

        init(package: ThreeMFPackage) {
            self.package = package
            xmlBudget = package.limits.modelXMLSize
        }

        mutating func part(_ path: String) throws -> Part {
            if let part = parts[path] { return part }
            guard let size = package.archive.uncompressedSize(at: path) else { throw ModelFileError.damaged }
            guard size <= UInt64(xmlBudget) else { throw ModelFileError.tooComplex }
            guard let data = package.archive.data(at: path, maximumSize: xmlBudget, flag: package.flag) else {
                try package.flag?.check()
                throw ModelFileError.damaged
            }
            xmlBudget -= data.count
            let part = try ThreeMFPackage.parse(data, limits: package.limits, flag: package.flag)
            parts[path] = part
            return part
        }

        mutating func place(_ placement: Placement, in path: String, parent: simd_double4x4, depth: Int) throws {
            let limits = package.limits
            placements += 1
            // Components may form a cycle or multiply without end.
            guard depth <= limits.componentDepth else { throw ModelFileError.damaged }
            guard placements <= limits.placements else { throw ModelFileError.tooComplex }
            if placements & 0xFF == 0 { try package.flag?.check() }
            let path = placement.path ?? path
            guard let object = try part(path).objects[placement.object] else { throw ModelFileError.damaged }
            guard object.isPrinted else { return }
            let transform = parent * placement.transform
            if !object.indices.isEmpty {
                guard (indices.count + object.indices.count) / 3 <= limits.triangles,
                      positions.count + object.positions.count <= limits.vertices else { throw ModelFileError.tooComplex }
                let base = UInt32(positions.count)
                for position in object.positions {
                    let placed = transform * SIMD4(SIMD3<Double>(position), 1)
                    let point = SIMD3<Float>(Float(placed.x), Float(placed.y), Float(placed.z))
                    guard ModelGeometry.isUsable(point) else { throw ModelFileError.damaged }
                    positions.append(point)
                }
                if simd_determinant(transform) < 0 {
                    // A mirroring transform turns the triangles inside out.
                    for triangle in stride(from: 0, to: object.indices.count, by: 3) {
                        indices.append(base + object.indices[triangle])
                        indices.append(base + object.indices[triangle + 2])
                        indices.append(base + object.indices[triangle + 1])
                    }
                } else {
                    for index in object.indices { indices.append(base + index) }
                }
            }
            for component in object.components {
                try place(component, in: path, parent: transform, depth: depth + 1)
            }
        }
    }

    // MARK: - Model parts

    private static func parse(_ data: Data, limits: ModelLimits, flag: BlockingWorkQueue.CancellationFlag?) throws -> Part {
        try utf8(data).withUnsafeBytes { raw in
            var scanner = ModelXMLScanner(raw.bindMemory(to: UInt8.self))
            var part = Part()
            var object = Object()
            var objectID: UInt32?
            var isInMesh = false
            var elements = 0
            while let event = try scanner.next() {
                elements += 1
                if elements & 0x3FFF == 0 { try flag?.check() }
                if event == .end {
                    if scanner.isElement("mesh") {
                        isInMesh = false
                    } else if scanner.isElement("object"), let id = objectID {
                        let count = UInt32(object.positions.count)
                        guard object.indices.allSatisfy({ $0 < count }), part.objects[id] == nil else { throw ModelFileError.damaged }
                        part.objects[id] = object
                        part.objectOrder.append(id)
                        objectID = nil
                    }
                    continue
                }
                if isInMesh {
                    if scanner.isElement("vertex") {
                        guard let x = scanner.number("x"), let y = scanner.number("y"), let z = scanner.number("z") else { throw ModelFileError.damaged }
                        guard object.positions.count < limits.vertices else { throw ModelFileError.tooComplex }
                        object.positions.append(SIMD3(Float(x), Float(y), Float(z)))
                    } else if scanner.isElement("triangle") {
                        guard let a = scanner.integer("v1"), let b = scanner.integer("v2"), let c = scanner.integer("v3") else { throw ModelFileError.damaged }
                        guard object.indices.count / 3 < limits.triangles else { throw ModelFileError.tooComplex }
                        object.indices.append(a)
                        object.indices.append(b)
                        object.indices.append(c)
                    }
                } else if scanner.isElement("mesh") {
                    isInMesh = objectID != nil
                } else if scanner.isElement("object") {
                    guard let id = scanner.integer("id") else { throw ModelFileError.damaged }
                    objectID = id
                    object = Object()
                    object.isPrinted = scanner.string("type") != "other"
                } else if scanner.isElement("component"), objectID != nil {
                    object.components.append(try placement(scanner))
                } else if scanner.isElement("item") {
                    part.items.append(try placement(scanner))
                } else if scanner.isElement("model") {
                    guard let unit = millimeters(perUnit: scanner.string("unit")) else { throw ModelFileError.damaged }
                    part.millimetersPerUnit = unit
                }
            }
            return part
        }
    }

    private static func placement(_ scanner: ModelXMLScanner) throws -> Placement {
        guard let object = scanner.integer("objectid") else { throw ModelFileError.damaged }
        var transform = matrix_identity_double4x4
        if let values = try scanner.numbers("transform") {
            guard values.count == 12 else { throw ModelFileError.damaged }
            // Four rows of three numbers that multiply a row vector, which are the columns here.
            transform = simd_double4x4(columns: (
                SIMD4(values[0], values[1], values[2], 0), SIMD4(values[3], values[4], values[5], 0),
                SIMD4(values[6], values[7], values[8], 0), SIMD4(values[9], values[10], values[11], 1)
            ))
        }
        return Placement(object: object, path: scanner.string("path").map(partName), transform: transform)
    }

    /// The length of a 3MF unit; millimetres when the file names none.
    static func millimeters(perUnit unit: String?) -> Double? {
        switch unit {
        case nil, "millimeter": 1
        case "micron": 0.001
        case "centimeter": 10
        case "inch": 25.4
        case "foot": 304.8
        case "meter": 1000
        default: nil
        }
    }

    /// 3MF parts are UTF-8 or UTF-16; the latter is converted.
    private static func utf8(_ data: Data) throws -> Data {
        guard data.count >= 2 else { return data }
        let first = data[data.startIndex], second = data[data.startIndex + 1]
        guard (first == 0xFF && second == 0xFE) || (first == 0xFE && second == 0xFF) else { return data }
        guard let text = String(data: data, encoding: .utf16) else { throw ModelFileError.damaged }
        return Data(text.utf8)
    }
}
