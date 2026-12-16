import Foundation
import Testing
@testable import ExplorerCore

struct FolderTypeDetectorTests {
    private typealias F = CoreModelFixtures
    private typealias Detector = FolderTypeDetector

    private let home = CoreModelFixtures.home
    private var known: Detector.KnownFolders {
        Detector.KnownFolders(
            home: home, desktop: home.appendingPathComponent("Desktop"), documents: home.appendingPathComponent("Documents"),
            downloads: home.appendingPathComponent("Downloads"), pictures: home.appendingPathComponent("Pictures"),
            music: home.appendingPathComponent("Music"), movies: home.appendingPathComponent("Movies"),
            volumeRoots: [URL(fileURLWithPath: "/"), URL(fileURLWithPath: "/Volumes/USB")]
        )
    }

    private func detect(_ children: [FileItem], folder: URL? = nil, volume: VolumeClass = .localFast, autoDetect: Bool = true,
                        user: FolderType? = nil, rule: FolderType? = nil) -> Detector.Detection {
        Detector.detect(Detector.Input(folder: folder ?? home.appendingPathComponent("Projects/Mixed"), userChoice: user,
                                       subtreeRuleType: rule, children: children, volumeClass: volume, autoDetect: autoDetect,
                                       knownFolders: known))
    }

    private func files(_ names: [String]) -> [FileItem] { names.map { F.file($0) } }

    @Test func majorityOfMoreThanHalfWins() {
        let pictures = detect(files((1...6).map { "p\($0).jpg" } + (1...4).map { "d\($0).pdf" }))
        #expect(pictures.template == .pictures && pictures.source == .detected && pictures.folderType == .pictures)
        let tie = detect(files((1...5).map { "p\($0).jpg" } + (1...5).map { "d\($0).pdf" }))
        #expect(tie.template == .generalItems && tie.source == .detected)
        #expect(detect(files(["a.mp3", "b.mp3", "c.mp3"])).template == .music)
        #expect(detect(files(["a.mov", "b.mp4", "c.txt"])).template == .videos)
        #expect(detect(files(["a.docx", "b.xlsx", "c.pptx", "d.pages", "e.png"])).template == .documents)
    }

    @Test func emptyFoldersStayUndetermined() {
        let empty = detect([])
        #expect(empty.template == .generalItems && empty.source == .undetermined)
        let onlyFolders = detect([F.folder("A"), F.folder("B"), F.file("App.app", kind: .package)])
        #expect(onlyFolders.source == .undetermined)
        let later = detect(files(["1.mp3", "2.mp3", "3.mp3"]))
        #expect(later.template == .music && later.source == .detected)
    }

    @Test func hiddenFilesFoldersAndPackagesAreIgnored() {
        let items = [F.file(".DS_Store"), F.file("hidden.pdf", flags: .hidden), F.folder("Sub"), F.file("Bundle.app", kind: .package), F.file("a.jpg")]
        #expect(detect(items).template == .pictures)
        #expect(Detector.classify(items) == .majority(.pictures))
    }

    @Test func onlyTheFirstTwoHundredChildrenCount() {
        let items = files((0..<200).map { "doc\($0).pdf" }) + files((0..<500).map { "img\($0).jpg" })
        #expect(detect(items).template == .documents)
    }

    @Test func userChoiceAndSubtreeRulesWin() {
        let pictures = files((1...10).map { "p\($0).jpg" })
        let user = detect(pictures, user: .music)
        #expect(user.template == .music && user.source == .user)
        let rule = detect(pictures, rule: .documents)
        #expect(rule.template == .documents && rule.source == .subtreeRule)
        #expect(detect(pictures, user: .videos, rule: .documents).source == .user)
    }

    @Test func knownFolders() {
        #expect(detect([], folder: home.appendingPathComponent("Documents")).template == .documents)
        #expect(detect([], folder: home.appendingPathComponent("Pictures")).template == .pictures)
        #expect(detect([], folder: home.appendingPathComponent("Music/")).template == .music)
        #expect(detect([], folder: home.appendingPathComponent("Movies")).template == .videos)
        let downloads = detect(files(["a.jpg", "b.jpg"]), folder: home.appendingPathComponent("Downloads"))
        #expect(downloads.template == .downloads && downloads.source == .known && downloads.folderType == .downloads)
        #expect(downloads.templateID == .downloads)
        #expect(detect(files(["a.jpg"]), folder: home.appendingPathComponent("Pictures")).templateID == .pictures)
        #expect(detect(files(["a.jpg"]), folder: home.appendingPathComponent("Desktop")).template == .generalItems)
        #expect(detect(files(["a.jpg"]), folder: home).template == .generalItems)
        #expect(detect(files(["a.jpg"]), folder: URL(fileURLWithPath: "/Volumes/USB")).source == .known)
        #expect(detect(files(["a.jpg", "b.jpg"]), folder: home.appendingPathComponent("Pictures/Holiday")).template == .pictures)
    }

    @Test func noSniffingOnSlowOrNetworkVolumesOrWhenDisabled() {
        let pictures = files((1...10).map { "p\($0).jpg" })
        for volume in [VolumeClass.network, .localSlow, .cloud] {
            let detection = detect(pictures, volume: volume)
            #expect(detection.template == .generalItems && detection.source == .undetermined, "\(volume)")
        }
        #expect(detect(pictures, volume: .localRotational).template == .pictures)
        #expect(detect(pictures, autoDetect: false).template == .generalItems)
    }

    @Test func packageContentsUseGeneralItems() {
        let input = Detector.Input(folder: home.appendingPathComponent("A.app/Contents"), children: files(["a.png", "b.png"]),
                                   isPackageContents: true, knownFolders: known)
        #expect(Detector.detect(input).template == .generalItems)
    }

    @Test func standardKnownFoldersComeFromFileManager() {
        let standard = Detector.KnownFolders.standard()
        #expect(standard.documents?.lastPathComponent == "Documents")
        #expect(standard.movies?.lastPathComponent == "Movies")
        #expect(standard.volumeRoots.contains(URL(fileURLWithPath: "/", isDirectory: true)))
    }
}
