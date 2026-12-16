import Foundation
import Testing
@testable import ExplorerCore

struct LocalizationTests {
    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerCoreResources.bundle.bundleURL.pathExtension == "bundle")
    }
}
