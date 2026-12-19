import AppKit
import Foundation
import Testing
@testable import ExplorerPreview

/// Foundation may call the preview's promise delegate on its file coordination queue (the same
/// crash as dragging an archive entry into a 3D slicer); the witnesses must not check the main actor.
struct PreviewFilePromiseThreadingTests {
    @Test func theDelegateAnswersOffTheMainThread() async {
        let delegate = PreviewFilePromiseDelegate(url: URL(fileURLWithPath: "/tmp/picture.png"))
        let answers: (name: String?, hasQueue: Bool) = await withCheckedContinuation { continuation in
            DispatchQueue(label: "PreviewFilePromiseThreadingTests.coordination").async {
                let provider = NSFilePromiseProvider(fileType: "public.png", delegate: delegate)
                let name = delegate.perform(NSSelectorFromString("filePromiseProvider:fileNameForType:"), with: provider, with: "public.png")?
                    .takeUnretainedValue() as? String
                let queue = delegate.perform(NSSelectorFromString("operationQueueForFilePromiseProvider:"), with: provider)?
                    .takeUnretainedValue() as? OperationQueue
                continuation.resume(returning: (name, queue != nil))
            }
        }
        #expect(answers.name == "picture.png")
        #expect(answers.hasQueue)
    }
}
