import ExplorerCore
import ExplorerTestSupport
import Foundation
import simd
import Testing
@testable import ExplorerPreview

/// VIEW-159, PANE-092: the STL and 3MF readers.
@Suite(.timeLimit(.minutes(3)))
struct ModelFileTests {
    private static func isClose(_ size: SIMD3<Double>?, _ x: Double, _ y: Double, _ z: Double) -> Bool {
        guard let size else { return false }
        return simd_distance(size, SIMD3(x, y, z)) < 1e-3
    }

    private static func read(_ url: URL, limits: ModelLimits = .standard) throws -> ModelGeometry {
        try #require(ModelFile(url: url)).geometry(of: url, limits: limits)
    }

    private static func read3MF(_ model: String, parts: [String: Data] = [:], limits: ModelLimits = .standard) throws -> ModelGeometry {
        let folder = try TemporaryDirectory()
        return try read(ModelFixtures.write3MF(to: folder.url("model.3mf"), in: folder, model: model, parts: parts), limits: limits)
    }

    // MARK: STL

    @Test func binarySTL() throws {
        for header in ["generated", "solid made by a program that starts binary files like text"] {
            let geometry = try STLParser.parse(ModelFixtures.binarySTL(header: header))
            #expect(geometry.facts.triangleCount == 12)
            #expect(geometry.facts.objectCount == 1)
            #expect(Self.isClose(geometry.facts.millimeters, 20, 20, 10))
        }
        // Data after the last triangle is ignored.
        #expect(try STLParser.parse(ModelFixtures.binarySTL() + Data("extra".utf8)).triangleCount == 12)
    }

    @Test func asciiSTLWithSeveralSolids() throws {
        let text = ModelFixtures.asciiSolid("vertex 1 2 3") + ModelFixtures.asciiSolid("second", 30, 5, 1)
        let geometry = try STLParser.parse(Data(text.utf8))
        #expect(geometry.facts.triangleCount == 24)
        #expect(geometry.facts.objectCount == 2)
        #expect(Self.isClose(geometry.facts.millimeters, 30, 20, 10))
        // Windows line ends and capital letters.
        let windows = text.uppercased().replacingOccurrences(of: "\n", with: "\r\n")
        #expect(try STLParser.parse(Data(windows.utf8)).triangleCount == 24)
    }

    @Test func brokenSTLFiles() throws {
        let binary = ModelFixtures.binarySTL()
        #expect(throws: ModelFileError.damaged) { try STLParser.parse(binary.prefix(300)) }
        #expect(throws: ModelFileError.damaged) { try STLParser.parse(Data("no model".utf8)) }
        #expect(throws: ModelFileError.damaged) { try STLParser.parse(Data()) }
        #expect(throws: ModelFileError.damaged) { try STLParser.parse(ModelFixtures.binarySTL(declared: .max)) }
        #expect(throws: ModelFileError.empty) { try STLParser.parse(Data("solid x\nendsolid x\n".utf8)) }
        #expect(throws: ModelFileError.empty) { try STLParser.parse(Data(count: 84)) }
        let ascii = ModelFixtures.asciiSolid("cut")
        for end in ["normal", "outer", "vertex", "endloop"] {
            // Cut off inside the last triangle.
            let cut = try #require(ascii.range(of: end, options: .backwards)).upperBound
            #expect(throws: ModelFileError.damaged, "cut after \(end)") { try STLParser.parse(Data(ascii[..<cut].utf8)) }
        }
        // Coordinates that are no numbers never reach the renderers.
        #expect(throws: ModelFileError.damaged) { try STLParser.parse(ModelFixtures.binarySTL(.nan, .nan, .infinity)) }
    }

    @Test func stlLimits() throws {
        var limits = ModelLimits.standard
        limits.triangles = 11
        #expect(throws: ModelFileError.tooComplex) { try STLParser.parse(ModelFixtures.binarySTL(), limits: limits) }
        #expect(throws: ModelFileError.tooComplex) { try STLParser.parse(Data(ModelFixtures.asciiSolid("a").utf8), limits: limits) }
        let folder = try TemporaryDirectory()
        let url = try folder.createFile("box.stl", data: ModelFixtures.binarySTL())
        limits.fileSize = 100
        #expect(throws: ModelFileError.tooComplex) { try Self.read(url, limits: limits) }
    }

    @Test(arguments: [("12", 12), ("-0.5", -0.5), ("+1.25e2", 125), ("1E-3", 0.001), (".5", 0.5), ("5.", 5), ("123456789012345678901234", 1.2345678901234568e23)])
    func numbers(text: String, value: Double) throws {
        let parsed = Array(text.utf8).withUnsafeBufferPointer { ModelByteScanner.number($0, 0..<$0.count) }
        #expect(abs(try #require(parsed) - value) <= abs(value) * 1e-12)
    }

    @Test(arguments: ["", "-", ".", "abc", "1x", "1e", "1e+", "nan", "inf", "0x10", "1,5", "1e999"])
    func invalidNumbers(text: String) {
        #expect(Array(text.utf8).withUnsafeBufferPointer { ModelByteScanner.number($0, 0..<$0.count) } == nil)
    }

    // MARK: 3MF

    @Test func simple3MF() throws {
        let geometry = try Self.read3MF(ModelFixtures.model(resources: ModelFixtures.boxObject(id: 1), build: "<item objectid=\"1\"/>"))
        #expect(geometry.facts.triangleCount == 12)
        #expect(geometry.facts.objectCount == 1)
        #expect(Self.isClose(geometry.facts.millimeters, 20, 20, 10))
    }

    @Test(arguments: [(nil, 1), ("millimeter", 1), ("micron", 0.001), ("centimeter", 10), ("inch", 25.4), ("foot", 304.8), ("meter", 1000)] as [(String?, Double)])
    func units(unit: String?, factor: Double) throws {
        let geometry = try Self.read3MF(ModelFixtures.model(unit: unit, resources: ModelFixtures.boxObject(id: 1, 2, 3, 4), build: "<item objectid=\"1\"/>"))
        let size = try #require(geometry.facts.millimeters)
        #expect(simd_distance(size, SIMD3(2, 3, 4) * factor) < 1e-4 * factor)
    }

    @Test func transformsComponentsAndSeveralObjects() throws {
        // Object 2 holds object 1 twice, the second one 30 mm to the right and turned by 90° around Z.
        let resources = ModelFixtures.boxObject(id: 1, 20, 10, 5)
            + "<object id=\"2\" type=\"model\"><components><component objectid=\"1\"/>"
            + "<component objectid=\"1\" transform=\"0 1 0 -1 0 0 0 0 1 30 0 0\"/></components></object>"
        // x: 0…20 and 30 − 10…30; y: 0…10 and 0…20.
        let one = try Self.read3MF(ModelFixtures.model(resources: resources, build: "<item objectid=\"2\"/>"))
        #expect(one.facts.triangleCount == 24)
        #expect(one.facts.objectCount == 1)
        #expect(Self.isClose(one.facts.millimeters, 30, 20, 5))
        // The build places it twice, once scaled by 2 and lifted.
        let two = try Self.read3MF(ModelFixtures.model(resources: resources, build: "<item objectid=\"2\"/><item objectid=\"2\" transform=\"2 0 0 0 2 0 0 0 2 0 0 100\"/>"))
        #expect(two.facts.triangleCount == 48)
        #expect(two.facts.objectCount == 2)
        #expect(Self.isClose(two.facts.millimeters, 60, 40, 110))
    }

    @Test func mirroredObjectsKeepTheirOutside() throws {
        func volume(_ geometry: ModelGeometry) -> Float {
            stride(from: 0, to: geometry.indices.count, by: 3).reduce(0) { sum, start in
                let corners = (0..<3).map { geometry.positions[Int(geometry.indices[start + $0])] }
                return sum + simd_dot(corners[0], simd_cross(corners[1], corners[2])) / 6
            }
        }
        let mirrored = try Self.read3MF(ModelFixtures.model(resources: ModelFixtures.boxObject(id: 1), build: "<item objectid=\"1\" transform=\"-1 0 0 0 1 0 0 0 1 0 0 0\"/>"))
        #expect(abs(volume(mirrored) - 4000) < 1)
    }

    @Test func modelPartsOfTheProductionExtension() throws {
        // Bambu Studio and OrcaSlicer keep every object in its own part, modifiers as type "other".
        let part = ModelFixtures.model(resources: ModelFixtures.boxObject(id: 1) + ModelFixtures.boxObject(id: 2, 500, 500, 500, type: "other"), build: "")
        let resources = "<object id=\"9\" type=\"model\"><components><component p:path=\"/3D/Objects/object_1.model\" objectid=\"1\"/>"
            + "<component p:path=\"/3D/Objects/object_1.model\" objectid=\"2\"/></components></object>"
        let model = ModelFixtures.model(resources: resources, build: "<item objectid=\"9\" transform=\"1 0 0 0 1 0 0 0 1 128 128 5\" printable=\"1\"/>")
        let geometry = try Self.read3MF(model, parts: ["3D/Objects/object_1.model": Data(part.utf8)])
        #expect(geometry.facts.triangleCount == 12)
        #expect(geometry.facts.objectCount == 1)
        #expect(Self.isClose(geometry.facts.millimeters, 20, 20, 10))
        #expect(throws: ModelFileError.damaged) { try Self.read3MF(model) }
    }

    @Test func broken3MFFiles() throws {
        let box = ModelFixtures.boxObject(id: 1)
        let item = "<item objectid=\"1\"/>"
        let complete = ModelFixtures.model(resources: box, build: item)
        let damaged = [
            String(complete.dropLast(30)),
            ModelFixtures.model(resources: box, build: "<item objectid=\"7\"/>"),
            ModelFixtures.model(resources: box, build: "<item objectid=\"1\" transform=\"1 0 0\"/>"),
            ModelFixtures.model(resources: box.replacingOccurrences(of: "v1=\"0\"", with: "v1=\"8\""), build: item),
            ModelFixtures.model(resources: box.replacingOccurrences(of: "v1=\"0\"", with: "v1=\"-1\""), build: item),
            ModelFixtures.model(resources: box.replacingOccurrences(of: "x=\"20.0\"", with: "x=\"NaN\""), build: item),
            ModelFixtures.model(unit: "parsec", resources: box, build: item),
            // A component that contains itself.
            ModelFixtures.model(resources: "<object id=\"1\"><components><component objectid=\"1\"/></components></object>", build: item),
            // Document types are forbidden, so entities can neither multiply nor read other files.
            complete.replacingOccurrences(of: "<!-- generated -->", with: "<!DOCTYPE model [<!ENTITY a SYSTEM \"file:///etc/passwd\">]>"),
        ]
        for (index, model) in damaged.enumerated() {
            #expect(throws: ModelFileError.damaged, "case \(index)") { try Self.read3MF(model) }
        }
        #expect(throws: ModelFileError.empty) { try Self.read3MF(ModelFixtures.model(resources: "", build: "")) }

        let folder = try TemporaryDirectory()
        let text = try folder.createFile("text.3mf", contents: "no package")
        #expect(throws: ModelFileError.damaged) { try Self.read(text) }
        let whole = try Data(contentsOf: ModelFixtures.writeBox3MF(to: folder.url("whole.3mf"), in: folder))
        let cut = try folder.createFile("cut.3mf", data: whole.prefix(whole.count / 2))
        #expect(throws: ModelFileError.damaged) { try Self.read(cut) }
        let foreign = try folder.createFile("other/readme.txt", contents: "x").deletingLastPathComponent()
        #expect(throws: ModelFileError.damaged) { try Self.read(Fixtures.writeZip(of: foreign, to: folder.url("other.3mf"))) }
    }

    @Test func limitsOf3MFFiles() throws {
        let box = ModelFixtures.boxObject(id: 1)
        var limits = ModelLimits.standard
        limits.triangles = 20
        let twice = ModelFixtures.model(resources: box, build: "<item objectid=\"1\"/><item objectid=\"1\"/>")
        #expect(throws: ModelFileError.tooComplex) { try Self.read3MF(twice, limits: limits) }
        limits = .standard
        limits.modelXMLSize = 1_000
        #expect(throws: ModelFileError.tooComplex) { try Self.read3MF(twice, limits: limits) }
        // Every level doubles the level below: 2^25 placements without a single triangle.
        let levels = (2...26).map { id in
            "<object id=\"\(id)\"><components><component objectid=\"\(id - 1)\"/><component objectid=\"\(id - 1)\"/></components></object>"
        }.joined()
        let bomb = ModelFixtures.model(resources: "<object id=\"1\"><mesh><vertices/><triangles/></mesh></object>" + levels, build: "<item objectid=\"26\"/>")
        #expect(throws: ModelFileError.tooComplex) { try Self.read3MF(bomb) }
    }

    @Test func archivesWithImpossibleOffsetsAreRefused() throws {
        // ZIP64 values near the largest integer must not overflow.
        let folder = try TemporaryDirectory()
        for (offset, size) in [(UInt64.max - 10, UInt64(20)), (10, UInt64.max), (UInt64.max, UInt64.max)] {
            let end = ZipFormat.EndOfCentralDirectory(entriesOnDisk: .max, totalEntries: .max, centralDirectorySize: size, centralDirectoryOffset: offset)
            let data = Data([0x50, 0x4B, 0x03, 0x04]) + end.serializedZip64(recordOffset: 4) + end.serialized()
            let url = try folder.createFile("\(offset)-\(size).3mf", data: data)
            #expect(throws: ModelFileError.damaged) { try Self.read(url) }
        }
    }

    @Test func inflatingStopsAtTheLimit() throws {
        let folder = try TemporaryDirectory()
        try folder.createFile("zeros/zeros.bin", data: Data(count: 20_000_000))
        let zip = try EmbeddedZip(url: Fixtures.writeZip(of: folder.url("zeros"), to: folder.url("zeros.zip")))
        #expect(zip.data(at: "zeros.bin", maximumSize: 20_000_000)?.count == 20_000_000)
        #expect(zip.data(at: "zeros.bin", maximumSize: 1_000_000) == nil)
        let compressed = try NSData(data: Data(count: 20_000_000)).compressed(using: .zlib) as Data
        #expect(throws: (any Error).self) { try EmbeddedZip.inflate(compressed, maximumSize: 1_000_000) }
    }

    @Test func cancellationStopsReading() async throws {
        let folder = try TemporaryDirectory()
        let stl = try folder.createFile("box.stl", data: ModelFixtures.binarySTL())
        let flag = BlockingWorkQueue.CancellationFlag()
        flag.cancel()
        #expect(throws: ExplorerError.self) { try ModelFile.stl.geometry(of: stl, flag: flag) }
        #expect(throws: ExplorerError.self) { try STLParser.parse(ModelFixtures.binarySTL(), flag: flag) }
        let threeMF = try ModelFixtures.writeBox3MF(to: folder.url("box.3mf"), in: folder)
        #expect(throws: ExplorerError.self) { try ModelFile.threeMF.geometry(of: threeMF, flag: flag) }
    }
}
