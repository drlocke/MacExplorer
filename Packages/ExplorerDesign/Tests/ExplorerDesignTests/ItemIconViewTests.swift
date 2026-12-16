import AppKit
import ExplorerCore
import ExplorerPreview
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerDesign

/// VIEW-165, VIEW-103, VIEW-160, VIEW-163, VIEW-164, DEV-062: badge positions and priority, and
/// loading through the image provider.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ItemIconViewTests {
    let iconRect = CGRect(x: 0, y: 0, width: 96, height: 96)

    func plan(_ content: ItemIconContent, thumbnail: Bool = false, duration: String? = nil,
              environment: ItemStyle.Environment = .init()) -> ItemBadgePlan {
        ItemBadgePlanner.plan(for: content, showsThumbnail: thumbnail, videoDuration: duration,
                              style: ItemStyle(state: content.visualState, environment: environment, shape: .icon), iconRect: iconRect)
    }

    func frame(of kind: ItemBadgeKind, in plan: ItemBadgePlan) -> CGRect? {
        plan.badges.first { $0.kind == kind }?.frame
    }

    @Test func aLockedQuarantinedAliasToACloudFileShowsEveryBadgeAtItsPosition() throws {
        let item = TestItems.file("Report.pdf", kind: .alias, flags: [.locked, .quarantined], cloud: .cloudOnly,
                                  linkTarget: URL(fileURLWithPath: "/Fixtures/Target.pdf"))
        let content = ItemIconContent(item: item, iconSize: 96, marksQuarantine: true)
        let result = plan(content)
        let edge = IconBadgeLayout.badgeEdge(forIconEdge: 96)
        // The arrow is part of IconService's alias icon; it is still a spoken state.
        #expect(result.states.contains(.icon(.aliasArrow)))
        #expect(frame(of: .icon(.aliasArrow), in: result) == nil)
        let cloud = try #require(frame(of: .icon(.cloud(.cloudOnly)), in: result))
        #expect(cloud.maxX == iconRect.maxX && cloud.minY == iconRect.minY)
        let lock = try #require(frame(of: .icon(.locked), in: result))
        #expect(lock.maxX == iconRect.maxX && lock.maxY == iconRect.maxY)
        let quarantine = try #require(frame(of: .icon(.quarantined), in: result))
        #expect(quarantine.maxX < lock.minX && quarantine.maxY == iconRect.maxY)
        #expect(lock.width == edge && edge == 24)
    }

    @Test func thumbnailsGetTheLinkArrowAsALayerAtTheBottomLeft() throws {
        let item = TestItems.file("Photo.jpg", kind: .symlink, linkTarget: URL(fileURLWithPath: "/Fixtures/Real.jpg"))
        let result = plan(ItemIconContent(item: item, iconSize: 96, requestsThumbnail: true), thumbnail: true)
        let arrow = try #require(frame(of: .icon(.symbolicLinkArrow), in: result))
        #expect(arrow.minX == 0 && arrow.minY == 0)
    }

    @Test func brokenLinksShowTheBrokenBadgeUnlessTurnedOff() {
        let broken = TestItems.file("Gone.pdf", kind: .alias, linkTarget: nil)
        #expect(plan(ItemIconContent(item: broken, iconSize: 96)).states.contains(.icon(.brokenLink)))
        #expect(plan(ItemIconContent(item: broken, iconSize: 96, marksBrokenLinks: false)).states.contains(.icon(.aliasArrow)))
    }

    @Test func aRegularFileShowsNoLinkBadge() {
        let result = plan(ItemIconContent(item: TestItems.file("Plain.txt"), iconSize: 96))
        #expect(result.states.isEmpty)
        #expect(result.badges.isEmpty)
    }

    @Test func quarantineBadgeOnlyWhenMarkingIsOn() {
        let item = TestItems.file("Download.zip", flags: [.quarantined])
        #expect(!plan(ItemIconContent(item: item, iconSize: 96)).states.contains(.icon(.quarantined)))
        #expect(plan(ItemIconContent(item: item, iconSize: 96, marksQuarantine: true)).states.contains(.icon(.quarantined)))
    }

    @Test func lockedFilesAndEncryptedImagesShowTheLockCompressedFilesNone() {
        #expect(plan(ItemIconContent(item: TestItems.file("L.txt", flags: [.locked]), iconSize: 96)).states == [.icon(.locked)])
        #expect(plan(ItemIconContent(item: TestItems.file("Secret.dmg"), iconSize: 96, isEncrypted: true)).states == [.icon(.locked)])
        #expect(plan(ItemIconContent(item: TestItems.file("C.txt", flags: [.compressed]), iconSize: 96)).states.isEmpty)
    }

    @Test func theApplicationIconAppearsOnlyOnLargeThumbnailsWithoutACloudBadge() throws {
        let image = TestItems.file("Photo.jpg", type: .jpeg)
        let onThumbnail = plan(ItemIconContent(item: image, iconSize: 96, requestsThumbnail: true), thumbnail: true)
        let appIcon = try #require(frame(of: .applicationIcon, in: onThumbnail))
        #expect(appIcon.width == 24 && appIcon.maxX == 96 && appIcon.minY == 0)
        #expect(frame(of: .applicationIcon, in: plan(ItemIconContent(item: image, iconSize: 96))) == nil)
        let off = ItemIconContent(item: image, iconSize: 96, requestsThumbnail: true, showsFileIconOnThumbnails: false)
        #expect(frame(of: .applicationIcon, in: plan(off, thumbnail: true)) == nil)
        let cloudImage = TestItems.file("Cloud.jpg", type: .jpeg, cloud: .downloaded)
        let cloud = plan(ItemIconContent(item: cloudImage, iconSize: 96, requestsThumbnail: true), thumbnail: true)
        #expect(frame(of: .applicationIcon, in: cloud) == nil)
        #expect(frame(of: .icon(.cloud(.available)), in: cloud) != nil)
        let small = ItemBadgePlanner.plan(for: ItemIconContent(item: image, iconSize: 32, requestsThumbnail: true), showsThumbnail: true,
                                          style: ItemStyle(state: .init()), iconRect: CGRect(x: 0, y: 0, width: 32, height: 32))
        #expect(!small.badges.contains { $0.kind == .applicationIcon })
    }

    @Test func videoDurationGoesBottomLeftUnlessAnAliasArrowIsThere() {
        let video = TestItems.file("Clip.mov", type: .quickTimeMovie)
        let content = ItemIconContent(item: video, iconSize: 96, requestsThumbnail: true, showsVideoDuration: true)
        #expect(plan(content, thumbnail: true, duration: "3:12").badges.contains { $0.kind == .videoDuration("3:12") })
        let alias = TestItems.file("Clip.mov", kind: .alias, type: .quickTimeMovie, linkTarget: URL(fileURLWithPath: "/Fixtures/Real.mov"))
        let aliased = ItemIconContent(item: alias, iconSize: 96, requestsThumbnail: true, showsVideoDuration: true)
        #expect(!plan(aliased, thumbnail: true, duration: "3:12").badges.contains { $0.kind == .videoDuration("3:12") })
    }

    @Test func theCheckBoxTakesTheTopLeftAndTheHiddenBadgeMovesRight() throws {
        let item = TestItems.file(".hidden.txt")
        let environment = ItemStyle.Environment(showsNonColorBadges: true)
        let result = plan(ItemIconContent(item: item, iconSize: 96, checkbox: .on), environment: environment)
        let checkbox = try #require(frame(of: .checkbox(.on), in: result))
        #expect(checkbox.minX == 0 && checkbox.maxY == 96)
        let hidden = try #require(frame(of: .mini(.hidden), in: result))
        #expect(hidden.minX > checkbox.maxX - 1)
    }

    @Test func cloudStateCanBeLeftToTheStatusColumn() {
        let item = TestItems.file("Doc.pages", cloud: .pinned)
        #expect(plan(ItemIconContent(item: item, iconSize: 16, showsCloudBadge: false)).badges.isEmpty)
        #expect(plan(ItemIconContent(item: item, iconSize: 16)).states == [.icon(.cloud(.pinned))])
    }

    @Test func sharingAndGitSitLeftOfTheCloudBadge() throws {
        let item = TestItems.file("Shared.key", cloud: .downloaded)
        let result = plan(ItemIconContent(item: item, iconSize: 96, gitStatus: .modified, isShared: true))
        let cloud = try #require(frame(of: .icon(.cloud(.available)), in: result))
        let shared = try #require(frame(of: .icon(.shared), in: result))
        let git = try #require(frame(of: .icon(.gitStatus(.modified)), in: result))
        #expect(shared.maxX < cloud.minX && git.maxX < shared.minX)
    }

    @Test func folderAccessBadgesAreSpokenStates() {
        let folder = TestItems.folder("Drop Box")
        let result = plan(ItemIconContent(item: folder, iconSize: 96, folderAccess: .writeOnly))
        #expect(result.states == [.icon(.dropBox)])
        #expect(!result.additionalAccessibilityStates.isEmpty)
    }

    @Test(arguments: [(CloudItemStatus.cloudOnly, "Available when online", "Verfügbar, wenn online"),
                      (.pinned, "Always available on this device", "Immer auf diesem Gerät verfügbar")])
    func cloudBadgesHaveTheAvailabilityWording(status: CloudItemStatus, english: String, german: String) {
        let item = TestItems.file("Doc.pdf", cloud: status)
        let content = ItemIconContent(item: item, iconSize: 96)
        let englishStates = LocalizationOverride.withLanguage("en") { plan(content).additionalAccessibilityStates }
        let germanStates = LocalizationOverride.withLanguage("de") { plan(content).additionalAccessibilityStates }
        #expect(englishStates == [english])
        #expect(germanStates == [german])
    }

    @Test func linkBadgesAreDescribedAsAliasOrSymbolicLink() {
        let alias = TestItems.file("A", kind: .alias, linkTarget: URL(fileURLWithPath: "/x"))
        let link = TestItems.file("L", kind: .symlink, linkTarget: URL(fileURLWithPath: "/x"))
        LocalizationOverride.withLanguage("en") {
            let descriptor = AXItemDescriptor(item: alias, verbosity: .brief)
            #expect(descriptor.label.contains("alias"))
            #expect(AXItemDescriptor(item: link, verbosity: .brief).label.contains("symbolic link"))
        }
        LocalizationOverride.withLanguage("de") {
            #expect(AXItemDescriptor(item: alias, verbosity: .brief).label.contains("Alias"))
            #expect(AXItemDescriptor(item: link, verbosity: .brief).label.contains("symbolischer Link"))
        }
    }
}

/// VIEW-140, VIEW-157, VIEW-160: the icon view loads through the provider and lays badges.
extension ItemIconViewTests {
    @Test func showsThePlaceholderAtOnceThenTheIcon() async {
        let provider = FakeImageProvider()
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        view.imageProvider = provider
        view.configure(ItemIconContent(item: TestItems.file("Doc.pdf"), iconSize: 96))
        #expect(view.displayedImage === provider.placeholderImage)
        await view.loadTask?.value
        #expect(view.displayedImage === provider.iconImage)
        #expect(!view.showsThumbnail)
    }

    @Test func thumbnailsReplaceTheIcon() async {
        let provider = FakeImageProvider()
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        view.imageProvider = provider
        view.configure(ItemIconContent(item: TestItems.file("Photo.jpg", type: .jpeg), iconSize: 96, requestsThumbnail: true))
        await view.loadTask?.value
        #expect(view.showsThumbnail)
        #expect(view.displayedImage === provider.thumbnailImage)
        #expect(view.badgePlan.badges.contains { $0.kind == .applicationIcon })
        #expect(provider.snapshot.applicationIcons == 1)
    }

    /// The centre pixel (sRGB, 0–255) of the view's layer tree rendered off screen.
    @MainActor
    static func centrePixel(of view: NSView) -> [Int] {
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        let width = Int(view.bounds.width)
        let height = Int(view.bounds.height)
        guard let layer = view.layer, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        layer.render(in: context)
        guard let data = context.data else { return [] }
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        let offset = ((height / 2) * width + width / 2) * 4
        return (0..<4).map { Int(bytes[offset + $0]) }
    }

    /// A11Y-G094: the app never tints or inverts thumbnails for Dark Mode: the item views show
    /// the same thumbnail with the same pixels in both appearances.
    @Test @MainActor func thumbnailsLookTheSameInDarkMode() async {
        let provider = FakeImageProvider()
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 64, height: 64))
        view.imageProvider = provider
        view.appearance = NSAppearance(named: .aqua)
        view.configure(ItemIconContent(item: TestItems.file("Photo.jpg", type: .jpeg), iconSize: 64, requestsThumbnail: true))
        await view.loadTask?.value
        #expect(view.showsThumbnail)
        let light = Self.centrePixel(of: view)
        view.appearance = NSAppearance(named: .darkAqua)
        await view.loadTask?.value
        #expect(view.showsThumbnail)
        #expect(view.displayedImage === provider.thumbnailImage, "the same image in Dark Mode")
        let dark = Self.centrePixel(of: view)
        #expect(light.count == 4 && light[3] == 255, "the thumbnail is drawn: \(light)")
        #expect(light == dark)
        #expect(view.layer?.filters == nil && view.layer?.compositingFilter == nil, "no colour filter on the view")
    }

    @Test func staleResultsOfAReusedViewAreDropped() async {
        let provider = FakeImageProvider(thumbnailDelay: .milliseconds(50))
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        view.imageProvider = provider
        view.configure(ItemIconContent(item: TestItems.file("First.jpg", type: .jpeg), iconSize: 96, requestsThumbnail: true))
        let first = view.loadTask
        view.configure(ItemIconContent(item: TestItems.file("Second.txt"), iconSize: 96))
        await first?.value
        await view.loadTask?.value
        #expect(!view.showsThumbnail)
        #expect(view.displayedImage === provider.iconImage)
        #expect(view.content?.item.name == "Second.txt")
    }

    @Test func ghostedItemsDrawTheImageAtHalfOpacity() {
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 48, height: 48))
        view.imageProvider = FakeImageProvider()
        view.configure(ItemIconContent(item: TestItems.file("Cut.txt"), iconSize: 48, isCut: true))
        #expect(view.imageAlpha == 0.5)
        let source = FakeAccessibilitySource(.init(increaseContrast: true))
        view.environment = AccessibilityEnvironment(source: source)
        view.configure(ItemIconContent(item: TestItems.file(".hidden"), iconSize: 48))
        #expect(abs(view.imageAlpha - 0.6) < 0.001)
        #expect(view.badgePlan.badges.contains { $0.kind == .mini(.hidden) })
        view.configure(ItemIconContent(item: TestItems.file("Normal.txt"), iconSize: 48))
        #expect(view.imageAlpha == 1)
    }

    @Test func iconBadgesComeFromTheProvider() {
        let provider = FakeImageProvider()
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        view.imageProvider = provider
        view.configure(ItemIconContent(item: TestItems.file("Locked.txt", flags: [.locked]), iconSize: 96))
        #expect(provider.snapshot.badges.contains(.locked))
        #expect(view.iconRect == CGRect(x: 0, y: 0, width: 96, height: 96))
    }

    @Test func layoutPassesThatChangeNothingKeepTheBadgeLayers() {
        let provider = FakeImageProvider()
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        view.imageProvider = provider
        view.configure(ItemIconContent(item: TestItems.file("Locked.txt", flags: [.locked]), iconSize: 96))
        let builds = view.badgeLayerBuildCount
        let requests = provider.snapshot.badges.count
        for _ in 0..<5 { view.layout() }
        #expect(view.badgeLayerBuildCount == builds)
        #expect(provider.snapshot.badges.count == requests)
        // A different badge set rebuilds the layers; so does another provider.
        view.configure(ItemIconContent(item: TestItems.file("Locked.txt", flags: [.locked, .quarantined]), iconSize: 96, marksQuarantine: true))
        #expect(view.badgeLayerBuildCount == builds + 1)
        #expect(provider.snapshot.badges.contains(.quarantined))
        let other = FakeImageProvider()
        view.imageProvider = other
        view.layout()
        #expect(view.badgeLayerBuildCount == builds + 2)
        #expect(other.snapshot.badges.contains(.locked))
    }

    @Test func theCheckBoxIsAnAccessibleSubview() throws {
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        view.imageProvider = FakeImageProvider()
        var toggles = 0
        view.onCheckboxToggle = { toggles += 1 }
        view.configure(ItemIconContent(item: TestItems.file("Pick.txt"), iconSize: 96, checkbox: .off))
        let checkbox = try #require(view.checkbox)
        #expect(checkbox.frame.width >= Metrics.minimumHitTarget)
        checkbox.performClick(nil)
        #expect(toggles == 1)
        view.configure(ItemIconContent(item: TestItems.file("Pick.txt"), iconSize: 96))
        #expect(view.checkbox == nil)
    }

    @Test func clearingDropsTheImage() {
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 48, height: 48))
        view.imageProvider = FakeImageProvider()
        view.configure(ItemIconContent(item: TestItems.file("Doc.pdf"), iconSize: 48))
        view.clear()
        #expect(view.displayedImage == nil)
        #expect(view.content == nil)
        #expect(view.badgePlan.badges.isEmpty)
    }

    @Test func videoDurationBadgesUseTheThumbnailDuration() async {
        let provider = FakeImageProvider(mediaDuration: 192)
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 96, height: 96))
        view.imageProvider = provider
        view.configure(ItemIconContent(item: TestItems.file("Clip.mov", type: .quickTimeMovie), iconSize: 96, requestsThumbnail: true,
                                       showsVideoDuration: true))
        await view.loadTask?.value
        #expect(view.badgePlan.badges.contains { if case .videoDuration = $0.kind { true } else { false } })
    }
}

/// A11Y-G092: colour-only signals get shape badges drawn in `labelColor`.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
struct ItemBadgeTests {
    @Test func differentiateWithoutColorBadgesCutHiddenCompressedAndEncryptedItems() {
        let environment = ItemStyle.Environment(showsNonColorBadges: true, colorsCompressedAndEncrypted: true)
        let item = TestItems.file(".secret.dmg", flags: [.compressed])
        let content = ItemIconContent(item: item, iconSize: 96, isCut: true, isEncrypted: true)
        let style = ItemStyle(state: content.visualState, environment: environment, shape: .icon)
        let plan = ItemBadgePlanner.plan(for: content, showsThumbnail: false, style: style, iconRect: CGRect(x: 0, y: 0, width: 96, height: 96))
        let kinds = plan.badges.map(\.kind)
        #expect(kinds.contains(.mini(.cut)))
        #expect(kinds.contains(.mini(.hidden)))
        #expect(kinds.contains(.mini(.compressed)))
        #expect(kinds.contains(.icon(.locked)))
        LocalizationOverride.withLanguage("en") {
            #expect(plan.additionalAccessibilityStates.contains("compressed"))
            #expect(plan.additionalAccessibilityStates.contains("encrypted"))
        }
    }

    @Test func withoutTheSettingsNoMiniBadgesAppear() {
        let content = ItemIconContent(item: TestItems.file(".cut.txt"), iconSize: 96, isCut: true)
        let plan = ItemBadgePlanner.plan(for: content, showsThumbnail: false, style: ItemStyle(state: content.visualState),
                                         iconRect: CGRect(x: 0, y: 0, width: 96, height: 96))
        #expect(!plan.badges.contains { if case .mini = $0.kind { true } else { false } })
    }

    @Test func miniBadgesAreDrawnInLabelColor() throws {
        #expect(Theme.badgeGlyph == NSColor.labelColor)
        let appearance = try #require(NSAppearance(named: .aqua))
        let image = MiniBadgeRenderer.image(symbol: ItemStyle.MiniBadge.cut.symbolName, edge: 24, scale: 2, appearance: appearance)
        #expect(image?.width == 48)
    }

    @Test func lowDiskSpaceAndTagShapesAreNonColourSignals() {
        LocalizationOverride.withLanguage("en") {
            #expect(CapacityBarModel(freeBytes: 1, totalBytes: 100).warningText == "Low disk space")
        }
        #expect(Set([TagColor.red, .orange, .yellow, .green, .blue, .purple, .gray].map(TagDotShape.init)).count == 7)
    }
}

/// DEV-012: the lock badge of read-only volumes.
@Suite(.limitedConcurrency, .timeLimit(.minutes(1)))
@MainActor
struct ReadOnlyVolumeBadgeTests {
    private func plan(_ item: FileItem) -> ItemBadgePlan {
        let content = ItemIconContent(item: item, iconSize: 64)
        let style = ItemStyle(state: ItemVisualState(), environment: ItemStyle.Environment(), shape: .icon)
        return ItemBadgePlanner.plan(for: content, showsThumbnail: false, style: style, iconRect: CGRect(x: 0, y: 0, width: 64, height: 64))
    }

    @Test func aReadOnlyVolumeGetsTheLockAtTheTopRightAndSaysReadOnly() {
        let volume = FileItem(url: URL(filePath: "/Volumes/ISO", directoryHint: .isDirectory), kind: .volume, flags: [.readOnly])
        let readOnly = plan(volume)
        let lock = readOnly.badges.first { $0.kind == .readOnlyVolume }
        #expect(lock != nil)
        #expect((lock?.frame.minX ?? 0) > 32 && (lock?.frame.minY ?? 0) > 32, "top-right in non-flipped coordinates")
        #expect(readOnly.additionalAccessibilityStates == [ItemBadgeKind.readOnlyVolumeDescription])
        LocalizationOverride.$language.withValue("en") { #expect(ItemBadgeKind.readOnlyVolumeDescription == "read-only") }
        LocalizationOverride.$language.withValue("de") { #expect(ItemBadgeKind.readOnlyVolumeDescription == "schreibgeschützt") }

        // Writable volumes and read-only folders get none; a locked volume keeps the ordinary lock.
        let writable = FileItem(url: URL(filePath: "/Volumes/USB", directoryHint: .isDirectory), kind: .volume)
        #expect(plan(writable).badges.isEmpty)
        let folder = FileItem(url: URL(filePath: "/Volumes/ISO/Docs", directoryHint: .isDirectory), kind: .folder, flags: [.readOnly])
        #expect(!plan(folder).badges.contains { $0.kind == .readOnlyVolume })
        let locked = FileItem(url: URL(filePath: "/Volumes/Old", directoryHint: .isDirectory), kind: .volume, flags: [.readOnly, .locked])
        #expect(plan(locked).badges.map(\.kind) == [.icon(.locked)])
    }

    @Test func theIconViewDrawsTheReadOnlyLockWithTheProvidersLockImage() async {
        let provider = FakeImageProvider()
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 64, height: 64))
        view.imageProvider = provider
        let volume = FileItem(url: URL(filePath: "/Volumes/ISO", directoryHint: .isDirectory), kind: .volume, flags: [.readOnly])
        view.configure(ItemIconContent(item: volume, iconSize: 64))
        view.layoutSubtreeIfNeeded()
        await view.loadTask?.value
        #expect(view.badgePlan.badges.contains { $0.kind == .readOnlyVolume })
        #expect(provider.snapshot.badges.contains(.locked))
    }
}

/// DEV-028: the tile of a camera or phone carries the read-only lock like a read-only volume;
/// MAC-G052: a download container without a live progress carries the "Partial download" badge.
@Suite(.limitedConcurrency, .timeLimit(.minutes(1)))
@MainActor
struct DeviceAndPartialDownloadBadgeTests {
    private let iconRect = CGRect(x: 0, y: 0, width: 64, height: 64)

    private func plan(_ content: ItemIconContent) -> ItemBadgePlan {
        let style = ItemStyle(state: content.visualState, environment: ItemStyle.Environment(), shape: .icon)
        return ItemBadgePlanner.plan(for: content, showsThumbnail: false, style: style, iconRect: iconRect)
    }

    /// A virtual item as the Model builds it (devices are read-only).
    private func virtualItem(_ key: String, name: String, flags: ItemFlags = []) throws -> FileItem {
        let url = try #require(URL(string: "macexplorer-item://item?d=e30"))
        return FileItem(id: ItemID(rawValue: "virtual:" + key), url: url, name: name, displayName: name, kind: .virtual, flags: flags)
    }

    @Test func aDeviceTileGetsTheReadOnlyLockAndSaysReadOnly() throws {
        let cameraTile = try virtualItem("device:cam-1", name: "EOS R6", flags: [.readOnly])
        let tile = plan(ItemIconContent(item: cameraTile, iconSize: 64))
        let lock = try #require(tile.badges.first { $0.kind == .readOnlyVolume })
        #expect(lock.frame.maxX == iconRect.maxX && lock.frame.maxY == iconRect.maxY, "top-right in non-flipped coordinates")
        #expect(tile.additionalAccessibilityStates == [ItemBadgeKind.readOnlyVolumeDescription])
        #expect(ItemBadgePlanner.showsReadOnlyLock(cameraTile))

        // Other virtual items (hosts, libraries) are not read-only and get no lock; neither do
        // the read-only folders and files on the device.
        let host = try virtualItem("host:nas", name: "NAS")
        #expect(!plan(ItemIconContent(item: host, iconSize: 64)).badges.contains { $0.kind == .readOnlyVolume })
        let deviceFolder = FileItem(url: URL(filePath: "/Fixtures/DCIM", directoryHint: .isDirectory), kind: .folder, flags: [.readOnly])
        #expect(!plan(ItemIconContent(item: deviceFolder, iconSize: 64)).badges.contains { $0.kind == .readOnlyVolume })
        let photo = FileItem(url: URL(filePath: "/Fixtures/IMG_0001.JPG"), kind: .file, flags: [.readOnly])
        #expect(!ItemBadgePlanner.showsReadOnlyLock(photo))
    }

    @Test func aPartialDownloadShowsItsBadgeUntilALiveProgressIsDrawn() throws {
        let download = FileItem(url: URL(filePath: "/Fixtures/Downloads/movie.mp4.crdownload"), kind: .file, flags: [.partialDownload])
        let still = plan(ItemIconContent(item: download, iconSize: 64))
        let badge = try #require(still.badges.first { $0.kind == .partialDownload })
        // Bottom-right, the corner of the cloud and transfer states.
        #expect(badge.frame.maxX == iconRect.maxX && badge.frame.minY == iconRect.minY)
        #expect(still.states.contains(.partialDownload))
        #expect(still.additionalAccessibilityStates == [ItemBadgeKind.partialDownloadDescription])
        LocalizationOverride.$language.withValue("en") { #expect(ItemBadgeKind.partialDownloadDescription == "Partial download") }
        LocalizationOverride.$language.withValue("de") { #expect(ItemBadgeKind.partialDownloadDescription == "Unvollständiger Download") }
        #expect(SymbolCatalog.Glyph.partialDownload.name == "arrow.down.circle.dotted")

        // While the browser publishes a progress, the bar replaces the badge.
        let live = plan(ItemIconContent(item: download, iconSize: 64, progress: ItemProgressOverlay(style: .bar, fraction: 0.4, isCancellable: true)))
        #expect(!live.badges.contains { $0.kind == .partialDownload })
        // A cloud badge keeps the corner; the download badge moves to its left.
        var syncing = download
        syncing.cloudStatus = .downloading(progress: nil)
        let both = plan(ItemIconContent(item: syncing, iconSize: 64))
        let cloud = try #require(both.badges.first { $0.kind == .icon(.cloud(.syncing)) })
        let moved = try #require(both.badges.first { $0.kind == .partialDownload })
        #expect(moved.frame.maxX < cloud.frame.minX)
        // Ordinary files have none.
        let file = FileItem(url: URL(filePath: "/Fixtures/Downloads/movie.mp4"), kind: .file)
        #expect(plan(ItemIconContent(item: file, iconSize: 64)).badges.isEmpty)
    }

    @Test func aPartialCopyFolderCarriesItsBadgeAndSaysItsLabel() throws {
        let folder = FileItem(url: URL(filePath: "/Fixtures/Backup", directoryHint: .isDirectory), kind: .folder)
        let plain = plan(ItemIconContent(item: folder, iconSize: 64))
        #expect(plain.badges.isEmpty)
        let partial = plan(ItemIconContent(item: folder, iconSize: 64, partialCopyLabel: "Partial copy"))
        let badge = try #require(partial.badges.first { $0.kind == .partialCopy("Partial copy") })
        #expect(badge.frame.maxX == iconRect.maxX && badge.frame.minY == iconRect.minY, "bottom-right")
        #expect(partial.additionalAccessibilityStates == ["Partial copy"])
        // Finder's own partial copy says so; an empty label draws nothing.
        #expect(plan(ItemIconContent(item: folder, iconSize: 64, partialCopyLabel: "Partial copy (Finder)")).additionalAccessibilityStates == ["Partial copy (Finder)"])
        #expect(plan(ItemIconContent(item: folder, iconSize: 64, partialCopyLabel: "")).badges.isEmpty)
        #expect(SymbolCatalog.Glyph.partialCopy.name == "exclamationmark.arrow.circlepath")
        #expect(SymbolCatalog.resolvedName("exclamationmark.arrow.circlepath") != SymbolCatalog.finalFallback)
    }

    @Test func theIconViewDrawsThePartialDownloadBadge() async {
        let provider = FakeImageProvider()
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: 64, height: 64))
        view.imageProvider = provider
        let download = FileItem(url: URL(filePath: "/Fixtures/Downloads/setup.dmg.download", directoryHint: .isDirectory), kind: .package,
                                flags: [.partialDownload])
        view.configure(ItemIconContent(item: download, iconSize: 64))
        view.layoutSubtreeIfNeeded()
        await view.loadTask?.value
        #expect(view.badgePlan.badges.contains { $0.kind == .partialDownload })
        #expect(view.accessibilityBadgeStates.contains(ItemBadgeKind.partialDownloadDescription))
        #expect(MiniBadgeRenderer.image(symbol: SymbolCatalog.Glyph.partialDownload.name, edge: 16, scale: 2,
                                        appearance: NSAppearance(named: .aqua) ?? NSAppearance()) != nil)
    }
}
