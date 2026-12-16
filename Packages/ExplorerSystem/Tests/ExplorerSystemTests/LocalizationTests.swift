import Foundation
import Testing
@testable import ExplorerSystem

struct LocalizationTests {
    @Test func resourceBundleIsAvailable() {
        #expect(ExplorerSystemResources.bundle.bundleURL.pathExtension == "bundle")
    }
}
