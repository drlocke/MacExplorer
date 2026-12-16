import Darwin
import Foundation
import Synchronization
import Testing
@testable import ExplorerFileSystem

/// The soft descriptor limit a launch asks for (OPS-G018, TABS-G11 step 1): min(10 240, hard
/// limit, `kern.maxfilesperproc`), never lowered. The system calls are injected, so no test
/// changes this process's limit.
struct DescriptorLimitTests {
    /// `RLIM_INFINITY` (a macro Swift does not import).
    static let infinity: rlim_t = (1 << 63) - 1

    /// A fake kernel: `setrlimit` refuses a soft limit above the hard limit or above
    /// `kern.maxfilesperproc` with `EINVAL`, as Darwin does.
    final class FakeKernel: Sendable {
        private struct State {
            var limit: rlimit
            var requests: [rlim_t] = []
        }

        let maximumFilesPerProcess: rlim_t?
        private let state: Mutex<State>

        init(soft: rlim_t, hard: rlim_t, maximumFilesPerProcess: rlim_t?) {
            self.maximumFilesPerProcess = maximumFilesPerProcess
            state = Mutex(State(limit: rlimit(rlim_cur: soft, rlim_max: hard)))
        }

        var soft: rlim_t { state.withLock { $0.limit.rlim_cur } }
        var requests: [rlim_t] { state.withLock { $0.requests } }

        var calls: DescriptorLimit.SystemCalls {
            DescriptorLimit.SystemCalls(
                getLimit: { self.state.withLock { $0.limit } },
                setLimit: { wanted in
                    self.state.withLock { state in
                        state.requests.append(wanted.rlim_cur)
                        if wanted.rlim_cur > wanted.rlim_max { return EINVAL }
                        if let maximum = self.maximumFilesPerProcess, wanted.rlim_cur > maximum { return EINVAL }
                        state.limit = wanted
                        return 0
                    }
                },
                maximumFilesPerProcess: { self.maximumFilesPerProcess }
            )
        }
    }

    @Test func theTargetIsTheSmallestOfOpenMaxTheHardLimitAndTheKernelLimit() {
        let infinity = Self.infinity
        #expect(DescriptorLimit.preferredLimit == 10_240)
        #expect(DescriptorLimit.targetLimit(soft: 256, hard: infinity, maximumFilesPerProcess: 245_760) == 10_240)
        #expect(DescriptorLimit.targetLimit(soft: 256, hard: 4_096, maximumFilesPerProcess: 245_760) == 4_096)
        #expect(DescriptorLimit.targetLimit(soft: 256, hard: infinity, maximumFilesPerProcess: 2_048) == 2_048)
        #expect(DescriptorLimit.targetLimit(soft: 256, hard: infinity, maximumFilesPerProcess: nil) == 10_240)
        // A larger inherited limit (Terminal, Xcode) is never lowered.
        #expect(DescriptorLimit.targetLimit(soft: 1_048_576, hard: infinity, maximumFilesPerProcess: 245_760) == 1_048_576)
    }

    @Test func aKernelLimitBelowOpenMaxIsRaisedToInsteadOfFailing() {
        // Before OPS-G018 was fixed, the launch asked for 10 240, setrlimit failed with EINVAL
        // and the app stayed at launchd's 256.
        let kernel = FakeKernel(soft: 256, hard: Self.infinity, maximumFilesPerProcess: 2_048)
        let result = DescriptorLimit.raiseSoftLimit(to: DescriptorLimit.preferredLimit, using: kernel.calls)
        #expect(result == 2_048)
        #expect(kernel.soft == 2_048)
        #expect(kernel.requests == [2_048], "one request, within kern.maxfilesperproc")
    }

    @Test func theUsualMacIsRaisedToOpenMax() {
        let kernel = FakeKernel(soft: 256, hard: Self.infinity, maximumFilesPerProcess: 245_760)
        #expect(DescriptorLimit.raiseSoftLimit(to: DescriptorLimit.preferredLimit, using: kernel.calls) == 10_240)
        #expect(kernel.soft == 10_240)
    }

    @Test func aRefusedRequestKeepsTheOldLimit() {
        // A kernel that refuses everything (for example a sandboxed or restricted process).
        let kernel = FakeKernel(soft: 256, hard: Self.infinity, maximumFilesPerProcess: 245_760)
        var calls = kernel.calls
        calls.setLimit = { _ in EPERM }
        #expect(DescriptorLimit.raiseSoftLimit(to: DescriptorLimit.preferredLimit, using: calls) == 256)
    }

    @Test func aHigherInheritedLimitIsNotTouched() {
        let kernel = FakeKernel(soft: 1_048_576, hard: Self.infinity, maximumFilesPerProcess: 245_760)
        #expect(DescriptorLimit.raiseSoftLimit(to: DescriptorLimit.preferredLimit, using: kernel.calls) == 1_048_576)
        #expect(kernel.requests.isEmpty)
    }

    @Test func theKernelLimitOfThisMacIsReadable() {
        let maximum = DescriptorLimit.maximumFilesPerProcess()
        #expect(maximum != nil)
        #expect((maximum ?? 0) >= 256)
    }
}
