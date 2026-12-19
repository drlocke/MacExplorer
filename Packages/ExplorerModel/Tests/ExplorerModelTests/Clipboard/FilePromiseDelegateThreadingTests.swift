import AppKit
import Foundation
import Testing
@testable import ExplorerModel

/// Foundation calls a promise delegate on its file coordination queue when the receiver asks
/// through file coordination (dragging an STL or 3MF file out of a ZIP archive into a 3D slicer
/// crashed 1.0.2). The SDK marks two requirements main-actor; the witnesses must not check it.
struct FilePromiseDelegateThreadingTests {
    @Test func theArchiveEntryDelegateAnswersOffTheMainThread() async {
        let delegate = ArchiveEntryPromiseDelegate(fileName: "part.3mf") { _ in }
        let answers: (name: String?, hasQueue: Bool) = await withCheckedContinuation { continuation in
            DispatchQueue(label: "FilePromiseDelegateThreadingTests.coordination").async {
                // Objective-C dispatch, as Foundation's NSFileProviderXPCMessenger does it.
                let provider = NSFilePromiseProvider(fileType: "public.data", delegate: delegate)
                let name = delegate.perform(NSSelectorFromString("filePromiseProvider:fileNameForType:"), with: provider, with: "public.data")?
                    .takeUnretainedValue() as? String
                let queue = delegate.perform(NSSelectorFromString("operationQueueForFilePromiseProvider:"), with: provider)?
                    .takeUnretainedValue() as? OperationQueue
                continuation.resume(returning: (name, queue != nil))
            }
        }
        #expect(answers.name == "part.3mf")
        #expect(answers.hasQueue)
    }
}
