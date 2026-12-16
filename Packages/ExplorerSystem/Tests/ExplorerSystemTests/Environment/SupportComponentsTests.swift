import AppKit
import ExplorerCore
import ExplorerTestSupport
import Foundation
import MachO
import Testing
@testable import ExplorerSystem

@Suite(.timeLimit(.minutes(3)))
struct SupportComponentsTests {
    @Test func preferenceValuesAreConvertedDefensively() {
        #expect(PreferenceValue.bool(NSNumber(value: 1)) == true)
        #expect(PreferenceValue.bool("NO") == false)
        #expect(PreferenceValue.bool("maybe") == nil)
        #expect(PreferenceValue.bool([1]) == nil)
        #expect(PreferenceValue.double(NSNumber(value: 1.5)) == 1.5)
        #expect(PreferenceValue.double(" 2.25 ") == 2.25)
        #expect(PreferenceValue.double(NSNumber(value: Double.infinity)) == nil)
        #expect(PreferenceValue.int(NSNumber(value: 42)) == 42)
        #expect(PreferenceValue.int("7") == 7)
        #expect(PreferenceValue.int(NSNumber(value: Double.nan)) == nil)
        #expect(PreferenceValue.string(3) == nil)
        #expect(PreferenceValue.dictionary(["a": 1])?["a"] as? Int == 1)
        #expect(PreferenceValue.array("x") == nil)
    }

    @Test func theCFPreferencesStoreReadsMissingKeysAsNil() {
        let store = CFPreferencesStore()
        #expect(store.value(forKey: "de.macexplorer.tests.missing", in: PreferenceDomain(applicationID: "de.macexplorer.tests.none")) == nil)
        #expect(PreferenceDomain.global.description == "global")
        #expect(PreferenceDomain.dock.description == "com.apple.dock")
    }

    @Test func theRealSchedulerRunsAndCancels() async throws {
        let scheduler = DeferredWorkScheduler()
        let counter = TickCounter()
        scheduler.schedule(after: .milliseconds(20)) { counter.increment() }
        let cancelled = scheduler.schedule(after: .milliseconds(20)) { counter.increment() }
        cancelled.cancel()
        let repeating = scheduler.scheduleRepeating(every: .milliseconds(15)) { counter.increment() }
        try await eventually(timeout: .seconds(5)) { counter.value >= 4 }
        repeating.cancel()
        let settled = counter.value
        try await Task.sleep(for: .milliseconds(80))
        #expect(counter.value <= settled + 1)
    }

    @Test func servicesGetTheFolderInEveryPasteboardForm() {
        let test = TestPasteboard()
        let folder = URL(fileURLWithPath: "/Users/alex/Projects", isDirectory: true)
        SystemServicePerformer.write(folder, to: test.pasteboard)
        #expect(test.pasteboard.string(forType: .fileURL).flatMap(URL.init(string:))?.path == folder.path)
        #expect(test.pasteboard.string(forType: .string) == folder.path)
        #expect(test.pasteboard.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String] == [folder.path])
    }

    @Test func theSystemCoordinatorRunsTheBody() throws {
        let directory = try TemporaryDirectory()
        let file = try directory.createFile("doc.txt", contents: "a")
        var ran = false
        try SystemFileCoordinator().coordinateReplacing(at: file) { url in
            ran = url.lastPathComponent == "doc.txt"
        }
        #expect(ran)
        #expect(throws: ExplorerError.self) {
            try SystemFileCoordinator().coordinateReplacing(at: file) { _ in throw ExplorerError(.writeFailed) }
        }
    }

    @Test func versionIdentifiersSurviveArchiving() throws {
        let data = try #require(SystemDocumentVersionStore.archive("identifier" as NSString))
        let unarchiver = try NSKeyedUnarchiver(forReadingFrom: data)
        unarchiver.requiresSecureCoding = false
        #expect(unarchiver.decodeObject(forKey: NSKeyedArchiveRootObjectKey) as? String == "identifier")
    }

    /// DEV-131: the service forwards to the injected analyzer; without one Visual Look Up is
    /// unsupported, and analyzer errors become `ExplorerError`s.
    @MainActor @Test func visualLookUpUsesTheInjectedAnalyzer() async throws {
        let image = URL(filePath: "/nonexistent/Blank.png")
        let unavailable = VisualLookUpService()
        #expect(!unavailable.isSupported)
        #expect(try await unavailable.hasResults(for: image) == false)
        let found = VisualLookUpService(analyzer: FakeVisualLookUpAnalyzer(result: .success(true)))
        #expect(found.isSupported)
        #expect(try await found.hasResults(for: image))
        let unsupported = VisualLookUpService(analyzer: FakeVisualLookUpAnalyzer(supported: false, result: .success(true)))
        #expect(!unsupported.isSupported)
        #expect(try await unsupported.hasResults(for: image) == false, "an unsupported device is never asked")
        let failing = VisualLookUpService(analyzer: FakeVisualLookUpAnalyzer(result: .failure(CocoaError(.fileReadCorruptFile))))
        await #expect(throws: ExplorerError.self) { try await failing.hasResults(for: image) }
    }

    /// VisionKit (or anything else that links ContactsUI) in this process lets XCTest's class
    /// enumeration run `+[CNContactStore initialize]`, which opens the user's address book when
    /// the test runner has Contacts access (INSIGHTS.md, Platform). ExplorerSystem must not link
    /// any framework of that chain.
    ///
    /// The check reads the load commands of the image that holds ExplorerSystem's code instead
    /// of the images loaded at the moment: tests running in parallel may load frameworks at run
    /// time (Sharing through `NSSharingService`), which made a process-wide check depend on the
    /// order of the tests; a run-time load after the class enumeration is harmless.
    @Test func noContactsFrameworkIsLinked() throws {
        let linked = try Self.linkedLibraries(ofImageContaining: unsafeBitCast(GitStatusService.self, to: UnsafeRawPointer.self))
        #expect(!linked.isEmpty)
        #expect(linked.contains { $0.contains("/AppKit.framework/") })
        let forbidden = ["/Contacts.framework/", "/ContactsUI.framework/", "/AddressBook.framework/", "/VisionKit.framework/", "/QuickLookUI.framework/"]
        let offending = linked.filter { path in forbidden.contains { path.contains($0) } }
        #expect(offending.isEmpty, "\(offending)")
    }

    /// The install names of the libraries the Mach-O image containing `address` links
    /// (`LC_LOAD_DYLIB`, weak, re-exported, lazy and upward loads).
    static func linkedLibraries(ofImageContaining address: UnsafeRawPointer) throws -> [String] {
        var info = Dl_info()
        guard dladdr(address, &info) != 0, let base = info.dli_fbase else { throw ExplorerError(.notFound) }
        let header = base.assumingMemoryBound(to: mach_header_64.self).pointee
        guard header.magic == 0xFEED_FACF else { throw ExplorerError(.unsupported) }  // MH_MAGIC_64
        // LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB, LC_REEXPORT_DYLIB, LC_LAZY_LOAD_DYLIB, LC_LOAD_UPWARD_DYLIB
        // (the macros with LC_REQ_DYLD are not imported into Swift).
        let dylibCommands: Set<UInt32> = [0xC, 0x8000_0018, 0x8000_001F, 0x20, 0x8000_0023]
        var names: [String] = []
        var cursor = UnsafeRawPointer(base).advanced(by: MemoryLayout<mach_header_64>.size)
        for _ in 0..<header.ncmds {
            let command = cursor.assumingMemoryBound(to: load_command.self).pointee
            if dylibCommands.contains(command.cmd) {
                let dylib = cursor.assumingMemoryBound(to: dylib_command.self).pointee
                names.append(String(cString: cursor.advanced(by: Int(dylib.dylib.name.offset)).assumingMemoryBound(to: CChar.self)))
            }
            cursor = cursor.advanced(by: Int(command.cmdsize))
        }
        return names
    }

    @Test func appIdentityOfTheTestRunner() {
        let identity = AppIdentity.current
        #expect(!identity.bundleIdentifier.isEmpty)
        #expect(!identity.buildVersion.isEmpty)
    }
}

final class TickCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    func increment() { lock.withLock { count += 1 } }
}

/// Answers Visual Look Up queries without VisionKit.
private struct FakeVisualLookUpAnalyzer: VisualLookUpAnalyzing {
    var supported = true
    let result: Result<Bool, CocoaError>

    var isSupported: Bool { supported }

    func hasResults(for url: URL) async throws -> Bool { try result.get() }
}
