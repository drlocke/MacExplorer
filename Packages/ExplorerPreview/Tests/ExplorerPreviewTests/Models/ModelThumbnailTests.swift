import CoreGraphics
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// VIEW-159: thumbnails of STL and 3MF models.
@Suite(.timeLimit(.minutes(3)))
struct ModelThumbnailTests {
    private struct Pixels {
        let bytes: [UInt8]
        let width: Int
        let height: Int

        init(_ image: CGImage) {
            width = image.width
            height = image.height
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            bytes.withUnsafeMutableBytes { buffer in
                let context = CGContext(data: buffer.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            }
            self.bytes = bytes
        }

        func pixel(_ x: Int, _ y: Int) -> [UInt8] { Array(bytes[(y * width + x) * 4..<(y * width + x) * 4 + 4]) }
        var coverage: Double { Double(stride(from: 3, to: bytes.count, by: 4).count { bytes[$0] > 0 }) / Double(width * height) }
        /// The distinct opaque greens, i.e. how many differently lit faces there are.
        var opaqueShades: Set<UInt8> { Set(stride(from: 0, to: bytes.count, by: 4).filter { bytes[$0 + 3] == 255 }.map { bytes[$0 + 1] }) }
    }

    private static func request(_ url: URL, pointSize: CGFloat = 96) -> ThumbnailRequest {
        ThumbnailRequest(url: url, pointSize: pointSize, scale: 2)
    }

    @Test func theRendererShowsThreeLitSidesOfABox() throws {
        let image = try ModelThumbnailRenderer.render(STLParser.parse(ModelFixtures.binarySTL(20, 20, 20)), pixelSize: 192)
        #expect(image.width == 192 && image.height == 192)
        let pixels = Pixels(image)
        #expect(pixels.pixel(0, 0)[3] == 0 && pixels.pixel(191, 191)[3] == 0, "the background is transparent")
        #expect(pixels.pixel(96, 96)[3] == 255)
        #expect((0.4...0.95).contains(pixels.coverage))
        let shades = pixels.opaqueShades.sorted()
        #expect(shades.count >= 3, "top, front and side differ")
        #expect(try #require(shades.last) - (try #require(shades.first)) > 40)
    }

    @Test func theNearerSurfaceHidesTheFartherOne() throws {
        // A plate with a tower: the picture must not depend on the order of the triangles.
        let plate = try STLParser.parse(ModelFixtures.binarySTL(40, 40, 2)), tower = try STLParser.parse(ModelFixtures.binarySTL(10, 10, 40))
        func joined(_ a: ModelGeometry, _ b: ModelGeometry) -> ModelGeometry {
            ModelGeometry(positions: a.positions + b.positions, indices: a.indices + b.indices.map { $0 + UInt32(a.positions.count) }, upAxis: .z,
                          facts: ModelFacts(millimeters: nil, triangleCount: 24, objectCount: 2))
        }
        let first = Pixels(try ModelThumbnailRenderer.render(joined(plate, tower), pixelSize: 128))
        let second = Pixels(try ModelThumbnailRenderer.render(joined(tower, plate), pixelSize: 128))
        let different = zip(first.bytes, second.bytes).count { abs(Int($0) - Int($1)) > 8 }
        #expect(Double(different) / Double(first.bytes.count) < 0.01)
    }

    @Test func modelsWithoutAPictureAreDrawn() async throws {
        let folder = try TemporaryDirectory()
        let stl = try folder.createFile("box.STL", data: ModelFixtures.binarySTL())
        let threeMF = try ModelFixtures.writeBox3MF(to: folder.url("box.3mf"), in: folder)
        let generator = SystemThumbnailGenerator(queueWidth: 1)
        let fromSTL = try await generator.makeThumbnail(for: Self.request(stl))
        let from3MF = try await generator.makeThumbnail(for: Self.request(threeMF))
        for thumbnail in [fromSTL, from3MF] {
            #expect(thumbnail.source == .model)
            #expect(!thumbnail.isDocumentStyle, "no page border around a model")
            #expect(thumbnail.cgImage.width == 192)
            #expect(Pixels(thumbnail.cgImage).coverage > 0.3)
        }
        #expect(Pixels(fromSTL.cgImage).bytes == Pixels(from3MF.cgImage).bytes, "the same model looks the same in both formats")
        #expect(generator.contentReads == 2)
    }

    @Test func thePictureOfTheSlicerIsPreferred() async throws {
        let folder = try TemporaryDirectory()
        let model = ModelFixtures.model(resources: ModelFixtures.boxObject(id: 1), build: "<item objectid=\"1\"/>")
        let picture = try Data(contentsOf: Fixtures.writeImage(to: folder.url("plate.png"), width: 256, height: 256))
        let generator = SystemThumbnailGenerator(queueWidth: 1)
        // By relationship, and at the usual place without one.
        let linked = try ModelFixtures.write3MF(to: folder.url("linked.3mf"), in: folder, model: model, parts: ["Auxiliaries/cover.png": picture], pictures: ["Auxiliaries/cover.png"])
        let usual = try ModelFixtures.write3MF(to: folder.url("usual.3mf"), in: folder, model: model, parts: ["Metadata/plate_1.png": picture])
        for url in [linked, usual] {
            let thumbnail = try await generator.makeThumbnail(for: Self.request(url))
            #expect(thumbnail.source == .embeddedPreview, "\(url.lastPathComponent)")
            #expect(thumbnail.cgImage.width == 192)
        }
        // Too small, or broken: the model is drawn.
        let tiny = try Data(contentsOf: Fixtures.writeImage(to: folder.url("tiny.png"), width: 32, height: 32))
        for (name, data) in [("tiny.3mf", tiny), ("broken.3mf", Data("no picture".utf8))] {
            let url = try ModelFixtures.write3MF(to: folder.url(name), in: folder, model: model, parts: ["Metadata/plate_1.png": data])
            #expect(try await generator.makeThumbnail(for: Self.request(url)).source == .model, "\(name)")
        }
    }

    @Test func blankPicturesAreRecognized() throws {
        func image(_ draw: (CGContext) -> Void) throws -> CGImage {
            let context = try #require(CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            draw(context)
            return try #require(context.makeImage())
        }
        #expect(ModelPicture.isBlank(try image { _ in }))
        #expect(ModelPicture.isBlank(try image { $0.setFillColor(gray: 1, alpha: 1); $0.fill(CGRect(x: 0, y: 0, width: 200, height: 200)) }))
        #expect(!ModelPicture.isBlank(try image { $0.setFillColor(gray: 0.5, alpha: 1); $0.fill(CGRect(x: 60, y: 60, width: 80, height: 80)) }))
    }

    @Test func brokenModelsKeepTheTypeIcon() async throws {
        let folder = try TemporaryDirectory()
        let broken = try folder.createFile("broken.3mf", contents: "no package")
        await #expect(throws: ThumbnailGenerationError.noThumbnail) {
            try await SystemThumbnailGenerator(queueWidth: 1).makeThumbnail(for: Self.request(broken))
        }
        let stl = try folder.createFile("broken.stl", contents: "no model")
        await #expect(throws: ThumbnailGenerationError.noThumbnail) {
            try await SystemThumbnailGenerator(quickLook: FakeQuickLookThumbnailer(), queueWidth: 1).makeThumbnail(for: Self.request(stl))
        }
    }

    @Test func cloudOnlyModelsAreNotRead() async throws {
        let folder = try TemporaryDirectory()
        for name in ["box.stl", "box.3mf"] {
            let url = try folder.createFile(name, data: ModelFixtures.binarySTL())
            var request = Self.request(url)
            request.isDataless = true
            let generator = SystemThumbnailGenerator(quickLook: FakeQuickLookThumbnailer(), queueWidth: 1)
            await #expect(throws: ThumbnailGenerationError.cloudOnly) { try await generator.makeThumbnail(for: request) }
            #expect(generator.contentReads == 0)
        }
    }
}
