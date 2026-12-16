import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerPreview

/// VIEW-150, VIEW-160, NAV-G021, TAB-020, VIEWS-G282: icons, badges and the icon cache.
@Suite(.timeLimit(.minutes(3)))
struct IconServiceTests {
    static func file(_ name: String, kind: ItemKind = .file, type: UTType? = nil, flags: ItemFlags = [], target: URL? = nil) -> FileItem {
        FileItem(url: URL(fileURLWithPath: "/tmp/icons/\(name)"), kind: kind, contentType: type ?? UTType(filenameExtension: (name as NSString).pathExtension),
                 flags: flags, linkTarget: target)
    }

    @Test func thousandFilesOfOneTypeCallThePerTypeAPIOnce() async {
        let source = CountingIconSource()
        let service = IconService(source: source)
        for index in 0..<1_000 {
            let request = IconRequest(item: Self.file("doc\(index).pdf"), pointSize: 32, scale: 2, appearance: .light)
            _ = await service.icon(for: request)
        }
        #expect(source.typeIconCalls == [UTType.pdf.identifier])
        #expect(source.fileIconCalls.isEmpty)
        let stats = service.statistics
        #expect(stats.typeIconLoads == 1)
        #expect(stats.cacheHits >= 999)
    }

    @Test(arguments: [16.0, 32.0, 48.0, 96.0, 256.0])
    func iconsAreRenderedAtTheExactSize(pointSize: Double) async throws {
        let service = IconService(source: CountingIconSource())
        let icon = try #require(await service.icon(for: IconRequest(item: Self.file("a.txt"), pointSize: pointSize, scale: 2, appearance: .light)))
        #expect(icon.cgImage.width == Int(pointSize * 2))
        #expect(Double(icon.pointSize) == pointSize)
        #expect(icon.makeNSImage().size == NSSize(width: pointSize, height: pointSize))
    }

    @Test func applicationsAndCustomIconsReadTheFileIcon() async {
        let source = CountingIconSource()
        let service = IconService(source: source)
        let app = FileItem(url: URL(fileURLWithPath: "/Applications/Fixture.app"), kind: .package, contentType: .applicationBundle)
        let custom = Self.file("Custom", kind: .folder, type: .folder, flags: [.customIcon])
        _ = await service.icon(for: IconRequest(item: app, pointSize: 32, scale: 2, appearance: .light))
        _ = await service.icon(for: IconRequest(item: custom, pointSize: 32, scale: 2, appearance: .light))
        #expect(source.fileIconCalls.count == 2)
    }

    @Test func customIconsAreNotReadOnNetworkVolumesByDefault() async {
        // VIEW-150: "On a network volume shim a folder's custom icon is not read by default."
        let source = CountingIconSource()
        let service = IconService(source: source)
        let custom = Self.file("Custom", kind: .folder, type: .folder, flags: [.customIcon])
        let settings = AppSettings()
        _ = await service.icon(for: IconRequest(item: custom, pointSize: 32, scale: 2, appearance: .light,
                                                allowsCustomIcon: settings.view.networkCustomIcons))
        #expect(source.fileIconCalls.isEmpty)
        #expect(source.typeIconCalls == [UTType.folder.identifier])
    }

    @Test func linksGetTheArrowBadgeAndRegularFilesDoNot() {
        let target = URL(fileURLWithPath: "/tmp/icons/target.txt")
        let symlink = IconRequest(item: Self.file("link", kind: .symlink, target: target), pointSize: 32, scale: 2, appearance: .light)
        let alias = IconRequest(item: Self.file("alias", kind: .alias, type: .aliasFile, target: target), pointSize: 32, scale: 2, appearance: .light)
        let lnk = IconRequest(item: Self.file("shortcut.lnk"), pointSize: 32, scale: 2, appearance: .light)
        let url = IconRequest(item: Self.file("site.url"), pointSize: 32, scale: 2, appearance: .light)
        let regular = IconRequest(item: Self.file("plain.txt"), pointSize: 32, scale: 2, appearance: .light)
        #expect(symlink.intrinsicBadges == [.symbolicLinkArrow])
        // Finder aliases read the file icon, which already contains the arrow.
        #expect(alias.usesFileIcon)
        #expect(alias.intrinsicBadges.isEmpty)
        #expect(lnk.intrinsicBadges == [.aliasArrow])
        #expect(url.intrinsicBadges == [.aliasArrow])
        #expect(regular.intrinsicBadges.isEmpty)
        // A symbolic link previews the target's type icon.
        #expect(symlink.contentType == .plainText)
    }

    @Test func brokenLinksShowTheBrokenBadgeWhenEnabled() {
        let broken = IconRequest(item: Self.file("dangling", kind: .symlink), pointSize: 32, scale: 2, appearance: .light)
        #expect(broken.isBrokenLink)
        #expect(broken.intrinsicBadges == [.brokenLink])
        let unmarked = IconRequest(item: Self.file("dangling", kind: .symlink), pointSize: 32, scale: 2, appearance: .light, marksBrokenLinks: false)
        #expect(unmarked.intrinsicBadges == [.symbolicLinkArrow])
    }

    @Test(arguments: [16.0, 32.0, 64.0, 256.0])
    func accessBadgesAtEverySize(pointSize: Double) async throws {
        // NAV-G021: drop box and no-access badges at 16, 32, 64 and 256 pt.
        let service = IconService(source: CountingIconSource())
        let folder = Self.file("Drop", kind: .folder, type: .folder)
        let plain = try #require(await service.icon(for: IconRequest(item: folder, pointSize: pointSize, scale: 2, appearance: .light)))
        let dropBox = try #require(await service.icon(for: IconRequest(item: folder, pointSize: pointSize, scale: 2, appearance: .light, folderAccess: .writeOnly)))
        let noAccess = try #require(await service.icon(for: IconRequest(item: folder, pointSize: pointSize, scale: 2, appearance: .light, folderAccess: .noAccess)))
        #expect(dropBox.badges == [.dropBox])
        #expect(noAccess.badges == [.noAccess])
        #expect(plain.badges.isEmpty)
        // Two folders of the same type but different access classes get different cached icons.
        #expect(dropBox.cgImage !== plain.cgImage)
        #expect(dropBox.cgImage !== noAccess.cgImage)
    }

    @Test func accessClassesMapToBadges() {
        #expect(FolderAccess.writeOnly.badge == .dropBox)
        #expect(FolderAccess.traverseOnly.badge == .noAccess)
        #expect(FolderAccess.noAccess.badge == .noAccess)
        #expect(FolderAccess.readOnly.badge == nil)
        #expect(FolderAccess.listOnly.badge == nil)
        #expect(FolderAccess.normal.badge == nil)
    }

    @Test func badgeDescriptionsInBothLanguages() {
        // NAV-G021: VoiceOver describes a write-only folder with "Drop box" / „Briefkasten“.
        #expect(LocalizationOverride.withLanguage("en") { IconBadge.dropBox.accessibilityDescription } == "drop box")
        #expect(LocalizationOverride.withLanguage("de") { IconBadge.dropBox.accessibilityDescription } == "Briefkasten")
        // VIEW-160: alias / symbolic link.
        #expect(LocalizationOverride.withLanguage("de") { IconBadge.aliasArrow.accessibilityDescription } == "Alias")
        #expect(!LocalizationOverride.withLanguage("de") { IconBadge.symbolicLinkArrow.accessibilityDescription }.isEmpty)
        #expect(LocalizationOverride.withLanguage("en") { IconBadge.noAccess.accessibilityDescription } == "no access")
    }

    @Test func badgePositionsFollowTheOverlayRules() {
        // VIEW-165: alias arrow bottom-left, cloud bottom-right, lock top-right, quarantine left of it.
        #expect(IconBadge.aliasArrow.position == .bottomLeading)
        #expect(IconBadge.brokenLink.position == .bottomLeading)
        #expect(IconBadge.cloud(.cloudOnly).position == .bottomTrailing)
        #expect(IconBadge.locked.position == .topTrailing)
        #expect(IconBadge.quarantined.position == .topTrailingInner)
        #expect(IconBadge.hidden.position == .topLeading)
        let rect = CGRect(x: 0, y: 0, width: 128, height: 128)
        #expect(IconBadgeLayout.frame(for: .bottomLeading, in: rect) == CGRect(x: 0, y: 0, width: 32, height: 32))
        #expect(IconBadgeLayout.frame(for: .topTrailing, in: rect).maxX == 128)
        #expect(IconBadgeLayout.badgeEdge(forIconEdge: 32) == 10)
        #expect(IconBadgeLayout.badgeEdge(forIconEdge: 16) == 9)
        #expect(IconBadgeLayout.badgeEdge(forIconEdge: 256) == 64)
    }

    @Test func separateBadgesForThumbnails() {
        let service = IconService(source: CountingIconSource())
        let badge = service.badge(.aliasArrow, pointSize: 24, scale: 2)
        #expect(badge?.cgImage.width == 48)
        #expect(service.badge(.aliasArrow, pointSize: 24, scale: 2)?.cgImage === badge?.cgImage)
        let thumbnail = ThumbnailImage(cgImage: TestImages.solid(width: 128, height: 96), scale: 2, source: .imageIO)
        let composite = service.composite(thumbnail, pointSize: 64, badges: [.symbolicLinkArrow])
        #expect(composite?.badges == [.symbolicLinkArrow])
        #expect(composite?.badgeDescription?.isEmpty == false)
    }

    @Test func iconCacheStaysWithinThirtyTwoMegabytes() async {
        let service = IconService(source: CountingIconSource())
        for index in 0..<400 {
            let type = UTType(filenameExtension: "ext\(index)") ?? .data
            _ = await service.icon(for: IconRequest(contentType: type, pointSize: 256, scale: 2))
            #expect(service.cacheUsage.bytes <= PreviewMemoryBudget.iconCacheLimit)
        }
    }

    @Test func memoryPressureTrimsTheIconCache() async {
        let service = IconService(source: CountingIconSource())
        for index in 0..<20 { _ = await service.icon(for: IconRequest(contentType: UTType(filenameExtension: "z\(index)") ?? .data, pointSize: 128, scale: 2)) }
        let before = service.cacheUsage.bytes
        service.handleMemoryPressure(.warning)
        #expect(service.cacheUsage.bytes <= before)
        service.handleMemoryPressure(.critical)
        #expect(service.cacheUsage.count == 0)
    }

    @Test func realSystemIconsForCommonItems() async throws {
        // VIEW-150: a .pdf, a .txt, an .app and a folder show their system icons at 16, 48, 96, 256 pt.
        let folder = try TemporaryDirectory()
        let pdf = try PDFFixtures.write(to: folder.url("doc.pdf"), pages: 1)
        let text = try folder.createFile("notes.txt", contents: "hello")
        let directory = try folder.createFolder("Folder")
        let service = IconService()
        for pointSize in [16.0, 48.0, 96.0, 256.0] {
            for (url, kind, type) in [(pdf, ItemKind.file, UTType.pdf), (text, .file, .plainText), (directory, .folder, .folder)] {
                let icon = await service.icon(for: IconRequest(url: url, contentType: type, kind: kind, pointSize: pointSize, scale: 2))
                #expect(icon?.cgImage.width == Int(pointSize * 2))
            }
        }
        let apps = ["/System/Applications/TextEdit.app", "/System/Applications/Calculator.app"].map(URL.init(fileURLWithPath:))
        if let app = apps.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
            let item = FileItem(url: app, kind: .package, contentType: .applicationBundle)
            let icon = await service.icon(for: IconRequest(item: item, pointSize: 48, scale: 2, appearance: .light))
            #expect(icon?.cgImage.width == 96)
        }
    }

    @Test func locationIconsAreLoadedOffTheMainActorAndCached() async throws {
        // TAB-020: a tab on a folder shows the folder's own icon at 16 pt.
        let folder = try TemporaryDirectory()
        let source = CountingIconSource()
        let service = IconService(source: source)
        let first = await service.locationIcon(for: folder.url, pointSize: 16, scale: 2)
        let second = await service.locationIcon(for: folder.url, pointSize: 16, scale: 2)
        #expect(first?.cgImage.width == 32)
        #expect(first?.cgImage === second?.cgImage)
        #expect(source.fileIconCalls.count == 1)
        let disconnected = await service.locationIcon(for: folder.url, pointSize: 16, scale: 2, overlays: [.disconnected])
        #expect(disconnected?.badges.contains(.disconnected) == true)
    }

    @MainActor
    @Test func fileIconsAreNeverReadOnTheMainThread() async throws {
        // TAB-020: "Icon loading never runs on the main actor."
        let folder = try TemporaryDirectory()
        let source = CountingIconSource()
        let service = IconService(source: source)
        let custom = FileItem(url: try folder.createFolder("Custom"), kind: .folder, contentType: .folder, flags: [.customIcon])
        _ = await service.icon(for: IconRequest(item: custom, pointSize: 16, scale: 2, appearance: .light))
        _ = await service.locationIcon(for: folder.url, pointSize: 16, scale: 2)
        #expect(source.fileIconCalls.count == 2)
        #expect(source.fileIconCallsOnMainThread == 0)
        // The synchronous placeholder never touches the file.
        let request = IconRequest(item: FileItem(url: folder.url("Other"), kind: .folder, contentType: .folder, flags: [.customIcon]),
                                  pointSize: 16, scale: 2, appearance: .light)
        #expect(service.placeholderIcon(for: request) != nil)
        #expect(source.fileIconCalls.count == 2)
    }

    @Test func specialFoldersUseTheirOwnSystemIcons() {
        let home = FileManager.default.homeDirectoryForCurrentUser
        #expect(SpecialFolderIcons.hasOwnIcon(home.appendingPathComponent("Downloads")))
        #expect(SpecialFolderIcons.hasOwnIcon(URL(fileURLWithPath: "/Applications")))
        #expect(!SpecialFolderIcons.hasOwnIcon(URL(fileURLWithPath: "/tmp")))
        let downloads = FileItem(url: home.appendingPathComponent("Downloads"), kind: .folder, contentType: .folder)
        #expect(IconRequest(item: downloads, pointSize: 16, scale: 2, appearance: .light).usesFileIcon)
    }

    @Test func gitStatusPriorityForFolders() {
        // D-29: a folder shows the highest-priority status of its contents.
        #expect(GitBadgeStatus.folderStatus(of: [.modified, .untracked, .added]) == .untracked)
        #expect(GitBadgeStatus.folderStatus(of: [.renamed, .mergeConflict]) == .mergeConflict)
        #expect(GitBadgeStatus.folderStatus(of: []) == nil)
        #expect(GitBadgeStatus.modified.letter == "M")
    }

    @Test func cloudStatesMapToBadges() {
        #expect(CloudBadgeState(.cloudOnly) == .cloudOnly)
        #expect(CloudBadgeState(.downloading(progress: 0.5)) == .syncing)
        #expect(CloudBadgeState(.pinned) == .pinned)
        #expect(CloudBadgeState(.downloaded) == .available)
        #expect(!CloudBadgeState.cloudOnly.label.isEmpty)
    }

    @Test func tagDotsShowTheLastThreeColoursOnce() {
        // VIEW-210 (PLAN §4.2: IconService badges include tag dots).
        let tags = [FinderTag(name: "Work", color: .red), FinderTag(name: "Plain"), FinderTag(name: "Home", color: .blue),
                    FinderTag(name: "Urgent", color: .red), FinderTag(name: "Later", color: .green), FinderTag(name: "Mine", color: .purple)]
        #expect(TagDotsLayout.colors(of: tags) == [.red, .green, .purple])
        #expect(TagDotsLayout.colors(of: [FinderTag(name: "Plain")]).isEmpty)
        #expect(TagDotsLayout.colors(of: [FinderTag(name: "A", color: .orange), FinderTag(name: "B", color: .orange)]) == [.orange])
        #expect(TagDotsLayout.size(dotCount: 0, diameter: 8) == .zero)
        #expect(TagDotsLayout.size(dotCount: 1, diameter: 8) == CGSize(width: 8, height: 8))
        #expect(TagDotsLayout.size(dotCount: 3, diameter: 10) == CGSize(width: 21, height: 10))
        #expect(TagDotsLayout.size(dotCount: 5, diameter: 10) == TagDotsLayout.size(dotCount: 3, diameter: 10))
        #expect(TagDotsLayout.frames(dotCount: 2, diameter: 10).map(\.minX) == [0, 5.5])
        #expect(TagColor.none.systemColor == nil)
        #expect(TagColor.allCases.filter { $0 != .none }.allSatisfy { $0.systemColor != nil })
    }

    @Test func tagDotsRenderAsOneCachedBitmap() throws {
        let service = IconService(source: CountingIconSource())
        let dots = try #require(service.tagDots([.red, .none, .blue], diameter: 8, scale: 2))
        #expect(dots.colors == [.red, .blue])
        #expect(dots.size == CGSize(width: 12.4, height: 8))
        #expect(dots.cgImage.height == 16)
        #expect(dots.cgImage.width == Int((12.4 * 2).rounded(.up)))
        #expect(dots.makeNSImage().size == NSSize(width: 12.4, height: 8))
        #expect(service.tagDots([.red, .blue], diameter: 8, scale: 2)?.cgImage === dots.cgImage)
        #expect(service.tagDots([.none]) == nil)
        #expect(service.tagDots([]) == nil)
        // The right dot is on top and blue in its centre.
        let pixel = try #require(Self.pixel(of: dots.cgImage, x: dots.cgImage.width - 8, y: 8))
        #expect(pixel.blue > pixel.red)
        let left = try #require(Self.pixel(of: dots.cgImage, x: 4, y: 8))
        #expect(left.red > left.blue)
        service.clearCache()
        #expect(service.tagDots([.red, .blue], diameter: 8, scale: 2)?.cgImage !== dots.cgImage)
    }

    @Test func tagDotsAreDescribedByTheirColourNames() {
        #expect(LocalizationOverride.withLanguage("en") { TagDotsLayout.accessibilityDescription(of: [.red, .blue]) } == "Red and Blue")
        #expect(LocalizationOverride.withLanguage("de") { TagDotsLayout.accessibilityDescription(of: [.red, .blue]) } == "Rot und Blau")
        #expect(TagDotsLayout.accessibilityDescription(of: []) == nil)
    }

    static func pixel(of image: CGImage, x: Int, y: Int) -> (red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8)? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let data = context.data else { return nil }
        let bytes = data.assumingMemoryBound(to: UInt8.self)
        // Bitmap rows start at the top.
        let offset = ((image.height - 1 - y) * image.width + x) * 4
        return (bytes[offset], bytes[offset + 1], bytes[offset + 2], bytes[offset + 3])
    }

    @Test func appearancesMapFromAppKit() {
        #expect(IconAppearance(NSAppearance(named: .darkAqua)!) == .dark)
        #expect(IconAppearance(NSAppearance(named: .aqua)!) == .light)
        #expect(IconAppearance.darkHighContrast.isDark)
    }
}
