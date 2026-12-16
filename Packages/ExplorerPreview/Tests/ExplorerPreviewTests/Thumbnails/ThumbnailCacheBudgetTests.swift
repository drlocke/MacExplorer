import CoreGraphics
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerPreview

/// VIEWS-G282: byte-limited caches, one size per item, retirement of other sizes.
@Suite(.timeLimit(.minutes(3)))
struct ThumbnailCacheBudgetTests {
    static let mebibyte = 1 << 20

    @Test(arguments: [(UInt64(4) << 30, 128), (UInt64(8) << 30, 245), (UInt64(16) << 30, 491), (UInt64(32) << 30, 768), (UInt64(64) << 30, 768)])
    func thumbnailBudgetIsClampedThreePercent(memory: UInt64, expectedMebibytes: Int) {
        let limit = PreviewMemoryBudget.thumbnailCacheLimit(physicalMemory: memory)
        #expect(limit / Self.mebibyte == expectedMebibytes)
        #expect(limit >= 128 * Self.mebibyte && limit <= 768 * Self.mebibyte)
    }

    @Test func iconCacheIsThirtyTwoMebibytes() {
        #expect(PreviewMemoryBudget.iconCacheLimit == 32 * Self.mebibyte)
    }

    @Test func costIsBytesPerRowTimesHeight() {
        // 256 pt at 2× = 512 px square RGBA = 1 MiB; 96 pt = 144 KiB; 48 pt = 36 KiB.
        #expect(PreviewMemoryBudget.cost(width: 512, height: 512) == Self.mebibyte)
        #expect(PreviewMemoryBudget.cost(width: 192, height: 192) == 144 * 1024)
        #expect(PreviewMemoryBudget.cost(width: 96, height: 96) == 36 * 1024)
        let image = ThumbnailImage(cgImage: TestImages.solid(width: 512, height: 512), scale: 2, source: .imageIO)
        #expect(image.cost >= Self.mebibyte)
    }

    static func key(_ item: String, pixels: Int, modified: Double = 0) -> ThumbnailKey {
        ThumbnailKey(itemID: ItemID(rawValue: item), modificationDate: Date(timeIntervalSince1970: modified), fileSize: 1, pixelSize: pixels, scale: 2, style: .bare)
    }

    static func image(_ pixels: Int) -> ThumbnailImage {
        ThumbnailImage(cgImage: TestImages.solid(width: pixels, height: pixels), scale: 2, source: .imageIO)
    }

    @Test func cacheCostNeverExceedsTheLimitAfterFiveThousandImages() {
        let limit = 8 * Self.mebibyte
        let cache = ThumbnailCache(limit: limit)
        let image = Self.image(512) // 1 MiB each
        for index in 0..<5_000 {
            cache.insert(image, for: Self.key("/folder/\(index).jpg", pixels: 512))
            #expect(cache.usage.bytes <= limit)
        }
        #expect(cache.usage.count <= 8)
        #expect(cache.usage.limit == limit)
    }

    @Test func leastRecentlyUsedEntriesAreEvictedFirst() {
        let image = Self.image(64)
        let cache = ThumbnailCache(limit: image.cost * 2)
        cache.insert(image, for: Self.key("/a", pixels: 64))
        cache.insert(image, for: Self.key("/b", pixels: 64))
        #expect(cache.image(for: Self.key("/a", pixels: 64)) != nil) // a is now most recent
        cache.insert(image, for: Self.key("/c", pixels: 64))
        #expect(cache.contains(Self.key("/a", pixels: 64)))
        #expect(!cache.contains(Self.key("/b", pixels: 64)))
        #expect(cache.contains(Self.key("/c", pixels: 64)))
    }

    @Test func otherSizesAreDroppedAfterTheRetirementDelay() async throws {
        let cache = ThumbnailCache(limit: 64 * Self.mebibyte, retirementDelay: .milliseconds(100))
        cache.insert(Self.image(192), for: Self.key("/x", pixels: 192))
        cache.insert(Self.image(512), for: Self.key("/x", pixels: 512))
        // Both sizes exist right after the zoom change (the old one as placeholder).
        #expect(cache.keys(for: ItemID(rawValue: "/x")).count == 2)
        #expect(cache.purgeRetiredSizes() == 0)
        try await Task.sleep(for: .milliseconds(150))
        #expect(cache.purgeRetiredSizes() == 1)
        #expect(cache.keys(for: ItemID(rawValue: "/x")).map(\.pixelSize) == [512])
    }

    @Test func aChangedFileReplacesTheOldEntryAtOnce() {
        let cache = ThumbnailCache(limit: 64 * Self.mebibyte)
        cache.insert(Self.image(64), for: Self.key("/x", pixels: 64, modified: 1))
        cache.insert(Self.image(64), for: Self.key("/x", pixels: 64, modified: 2))
        #expect(cache.keys(for: ItemID(rawValue: "/x")).count == 1)
        #expect(cache.image(for: Self.key("/x", pixels: 64, modified: 1)) == nil)
    }

    @Test func anyImagePrefersTheLargestSize() {
        let cache = ThumbnailCache(limit: 64 * Self.mebibyte)
        cache.insert(Self.image(96), for: Self.key("/x", pixels: 96))
        cache.insert(Self.image(512), for: Self.key("/x", pixels: 512))
        #expect(cache.anyImage(for: ItemID(rawValue: "/x"))?.cgImage.width == 512)
    }

    @Test func trimAndRetainOnlyFollowMemoryPressure() {
        let image = Self.image(512)
        let cache = ThumbnailCache(limit: 10 * Self.mebibyte)
        for index in 0..<10 { cache.insert(image, for: Self.key("/\(index)", pixels: 512)) }
        cache.trim(toFraction: 0.5)
        #expect(cache.usage.bytes <= 5 * Self.mebibyte + image.cost)
        cache.retainOnly([ItemID(rawValue: "/9")])
        #expect(cache.usage.count <= 1)
    }

    @Test func removeItemsUnderAFolder() {
        let cache = ThumbnailCache(limit: 64 * Self.mebibyte)
        cache.insert(Self.image(32), for: Self.key("/Volumes/USB/a.jpg", pixels: 32))
        cache.insert(Self.image(32), for: Self.key("/Volumes/USB2/b.jpg", pixels: 32))
        cache.removeItems(under: URL(fileURLWithPath: "/Volumes/USB"))
        #expect(!cache.contains(Self.key("/Volumes/USB/a.jpg", pixels: 32)))
        #expect(cache.contains(Self.key("/Volumes/USB2/b.jpg", pixels: 32)))
    }

    @Test func clearingEmptiesTheCache() {
        let cache = ThumbnailCache(limit: 64 * Self.mebibyte)
        cache.insert(Self.image(64), for: Self.key("/x", pixels: 64))
        cache.removeAll()
        #expect(cache.usage.bytes == 0)
        #expect(cache.usage.count == 0)
    }

    @Test func imagesLargerThanTheLimitAreNotStored() {
        let cache = ThumbnailCache(limit: 1024)
        cache.insert(Self.image(512), for: Self.key("/x", pixels: 512))
        #expect(cache.usage.count == 0)
    }

    @Test func byteLimitedCacheBasics() {
        var cache = ByteLimitedCache<String, Int>(limit: 10)
        #expect(cache.insert(1, for: "a", cost: 4).isEmpty)
        #expect(cache.insert(2, for: "b", cost: 4).isEmpty)
        #expect(cache.insert(3, for: "c", cost: 4) == ["a"])
        #expect(cache.keysByRecency == ["c", "b"])
        #expect(cache.value(for: "b") == 2)
        #expect(cache.keysByRecency == ["b", "c"])
        #expect(cache.peek("c") == 3)
        #expect(cache.keysByRecency == ["b", "c"])
        #expect(cache.setLimit(4) == ["c"])
        #expect(cache.totalCost == 4)
        cache.removeAll { key, _ in key == "b" }
        #expect(cache.count == 0)
        #expect(cache.insert(9, for: "big", cost: 99).isEmpty)
        #expect(!cache.contains("big"))
        // Slots are reused after removal.
        for index in 0..<100 { cache.insert(index, for: "k\(index)", cost: 1) }
        #expect(cache.count == 4)
        #expect(cache.totalCost == 4)
    }
}
