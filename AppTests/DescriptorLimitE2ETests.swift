import AppKit
import Darwin
import ExplorerCore
import ExplorerFileSystem
import ExplorerModel
import ExplorerTestSupport
import Foundation
import Testing
@testable import MacExplorer

extension AppE2E {
    /// The descriptor limit of a launch (OPS-G018): the app raises its soft `RLIMIT_NOFILE` to
    /// min(10 240, hard limit, `kern.maxfilesperproc`) before anything opens (a higher inherited
    /// limit stays), `-MXTestForceNOFILE` keeps a lower one, and processes MacExplorer starts
    /// inherit none of its descriptors.
    @Suite(.timeLimit(.minutes(2))) struct DescriptorLimitE2ETests {
        /// Runs the app in the snapshot mode (temporary stores, no user data) and returns the
        /// texts it reports.
        static func launch(_ extraArguments: [String]) async throws -> SnapshotTexts {
            let output = try TemporaryDirectory(prefix: "MacExplorerDescriptors")
            let process = Process()
            process.executableURL = Bundle.main.executableURL
            process.arguments = [LaunchArguments.snapshot, output.url.path, LaunchArguments.snapshotName, "limit"] + extraArguments
            var environment = ProcessInfo.processInfo.environment.filter { key, _ in !key.hasPrefix("XC") && !key.hasPrefix("DYLD_") && !key.hasPrefix("__XC") }
            environment["LLVM_PROFILE_FILE"] = "/dev/null"
            process.environment = environment
            process.standardOutput = FileHandle.nullDevice
            process.standardError = FileHandle.nullDevice
            try process.run()
            let status = await awaitChildExit(process)
            #expect(status == 0)
            return try JSONDecoder().decode(SnapshotTexts.self, from: Data(contentsOf: output.url.appending(component: "limit.json")))
        }

        /// The limit the specification asks for in a child of this process: raised to
        /// min(10 240, hard limit, `kern.maxfilesperproc`), never lowered below the inherited soft
        /// limit.
        static func expectedLimit() throws -> Int {
            var limit = rlimit()
            #expect(getrlimit(RLIMIT_NOFILE, &limit) == 0)
            var perProcess: Int32 = 0
            var size = MemoryLayout<Int32>.size
            #expect(sysctlbyname("kern.maxfilesperproc", &perProcess, &size, nil, 0) == 0)
            let hard = Int(clamping: limit.rlim_max)
            return max(Int(clamping: limit.rlim_cur), min(10_240, hard, Int(perProcess)))
        }

        /// At least the specified limit: on macOS 27 Foundation adds its own headroom when
        /// `NSFileHandle` is first used (the app triggers that before it sets the limit).
        @Test func aLaunchRaisesTheLimit() async throws {
            let texts = try await Self.launch([])
            let expected = try Self.expectedLimit()
            #expect((texts.descriptorLimit ?? 0) >= expected, "the launch raised the limit to \(texts.descriptorLimit ?? -1), expected at least \(expected)")
        }

        @Test func aForcedLimitIsKept() async throws {
            let texts = try await Self.launch([LaunchArguments.forceDescriptorLimit, "300"])
            #expect(texts.descriptorLimit == 300)
        }

        /// A tool MacExplorer runs sees only its standard input, output and error: the app's
        /// directory watchers, listings and stores are opened close-on-exec.
        @Test func childProcessesInheritNoDescriptors() async throws {
            let fixture = try await AppTestFixture.make()
            defer { fixture.tearDown() }
            try fixture.file("Documents/a.txt")
            _ = try await fixture.openWindow(at: fixture.home.appending(component: "Documents", directoryHint: .isDirectory))
            _ = try await fixture.openWindow(at: fixture.home)
            #expect(DescriptorLimit.openDescriptorCount() > 3, "the app holds descriptors of its own")
            let result = try await ProcessRunner().run(ProcessRequest(executable: URL(fileURLWithPath: "/bin/ls"), arguments: ["/dev/fd"]))
            let descriptors = Set(String(decoding: result.standardOutput, as: UTF8.self).split(separator: "\n").compactMap { Int($0) })
            // 0–2 are the child's standard streams; `ls` opens 3 and 4 itself (the same as from a
            // shell). An inherited descriptor of MacExplorer would show up above that.
            #expect(descriptors.isSubset(of: [0, 1, 2, 3, 4]), "the child sees \(descriptors.sorted())")
            #expect(DescriptorLimit.openDescriptorCount() > 5, "while the app holds more")
        }
    }
}
