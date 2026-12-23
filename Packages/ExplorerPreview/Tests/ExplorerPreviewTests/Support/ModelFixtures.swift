import ExplorerCore
import ExplorerTestSupport
import Foundation
import simd

/// Generated STL and 3MF files (VIEW-159, PANE-092).
enum ModelFixtures {
    /// The corners and the twelve outward triangles of a box.
    static func box(_ width: Float, _ depth: Float, _ height: Float) -> (vertices: [SIMD3<Float>], triangles: [[Int]]) {
        let vertices: [SIMD3<Float>] = [
            SIMD3(0, 0, 0), SIMD3(width, 0, 0), SIMD3(width, depth, 0), SIMD3(0, depth, 0),
            SIMD3(0, 0, height), SIMD3(width, 0, height), SIMD3(width, depth, height), SIMD3(0, depth, height),
        ]
        let triangles = [[0, 2, 1], [0, 3, 2], [4, 5, 6], [4, 6, 7], [0, 1, 5], [0, 5, 4], [1, 2, 6], [1, 6, 5], [2, 3, 7], [2, 7, 6], [3, 0, 4], [3, 4, 7]]
        return (vertices, triangles)
    }

    static func binarySTL(_ width: Float = 20, _ depth: Float = 20, _ height: Float = 10, header: String = "generated", declared: UInt32? = nil) -> Data {
        let (vertices, triangles) = box(width, depth, height)
        var data = Data(header.utf8.prefix(80))
        data.append(Data(count: 80 - data.count))
        data.append(FormatFixtures.littleEndian(declared ?? UInt32(triangles.count)))
        for triangle in triangles {
            data.append(Data(count: 12)) // no normal, as many programs write it
            for corner in triangle {
                for value in [vertices[corner].x, vertices[corner].y, vertices[corner].z] { data.append(FormatFixtures.littleEndian(value.bitPattern)) }
            }
            data.append(Data(count: 2))
        }
        return data
    }

    static func asciiSolid(_ name: String, _ width: Float = 20, _ depth: Float = 20, _ height: Float = 10) -> String {
        let (vertices, triangles) = box(width, depth, height)
        var text = "solid \(name)\n"
        for triangle in triangles {
            text += " facet normal 0 0 0\n  outer loop\n"
            for corner in triangle { text += "   vertex \(vertices[corner].x) \(vertices[corner].y)e0 \(vertices[corner].z)\n" }
            text += "  endloop\n endfacet\n"
        }
        return text + "endsolid \(name)\n"
    }

    /// `<object>` with the mesh of a box.
    static func boxObject(id: Int, _ width: Float = 20, _ depth: Float = 20, _ height: Float = 10, type: String = "model") -> String {
        let (vertices, triangles) = box(width, depth, height)
        return "<object id=\"\(id)\" type=\"\(type)\"><mesh><vertices>"
            + vertices.map { "<vertex x=\"\($0.x)\" y=\"\($0.y)\" z=\"\($0.z)\"/>" }.joined()
            + "</vertices><triangles>" + triangles.map { "<triangle v1=\"\($0[0])\" v2=\"\($0[1])\" v3=\"\($0[2])\" />" }.joined()
            + "</triangles></mesh></object>"
    }

    static func model(unit: String? = "millimeter", resources: String, build: String) -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <!-- generated -->
        <model \(unit.map { "unit=\"\($0)\" " } ?? "")xml:lang="en-US" xmlns="http://schemas.microsoft.com/3dmanufacturing/core/2015/02" xmlns:p="http://schemas.microsoft.com/3dmanufacturing/production/2015/06">
        <metadata name="Title">Fish &amp; Chips &lt;3</metadata>
        <resources>\(resources)</resources><build>\(build)</build></model>
        """
    }

    /// Writes a 3MF package; `parts` are further files by their path in the package.
    @discardableResult
    static func write3MF(to url: URL, in folder: TemporaryDirectory, model: String, parts: [String: Data] = [:], pictures: [String] = []) throws -> URL {
        let staging = "staging-\(url.lastPathComponent)"
        let relationships = "<Relationships xmlns=\"http://schemas.openxmlformats.org/package/2006/relationships\">"
            + "<Relationship Target=\"/3D/3dmodel.model\" Id=\"rel-1\" Type=\"http://schemas.microsoft.com/3dmanufacturing/2013/01/3dmodel\"/>"
            + pictures.map { "<Relationship Target=\"/\($0)\" Id=\"p\" Type=\"http://schemas.openxmlformats.org/package/2006/relationships/metadata/thumbnail\"/>" }.joined()
            + "</Relationships>"
        try folder.createFile("\(staging)/_rels/.rels", contents: relationships)
        try folder.createFile("\(staging)/3D/3dmodel.model", contents: model)
        for (path, data) in parts { try folder.createFile("\(staging)/\(path)", data: data) }
        return try Fixtures.writeZip(of: folder.url(staging), to: url)
    }

    /// A 3MF file with one box of 20 × 20 × 10 mm.
    @discardableResult
    static func writeBox3MF(to url: URL, in folder: TemporaryDirectory) throws -> URL {
        try write3MF(to: url, in: folder, model: model(resources: boxObject(id: 1), build: "<item objectid=\"1\"/>"))
    }
}
