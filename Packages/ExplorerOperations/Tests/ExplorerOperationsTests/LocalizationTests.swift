import Foundation
import Testing
@testable import ExplorerOperations

struct LocalizationTests {
    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerOperationsResources.bundle.bundleURL.pathExtension == "bundle")
    }
}
