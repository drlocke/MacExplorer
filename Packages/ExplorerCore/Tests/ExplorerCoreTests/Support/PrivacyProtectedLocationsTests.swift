import Foundation
import Testing
@testable import ExplorerCore

/// The TCC path rules that background work follows (NAV-151, OPS-072).
struct PrivacyProtectedLocationsTests {
    let home = "/Users/alex"

    @Test(arguments: [
        ("/Users/alex/Desktop", "/Users/alex/Desktop"),
        ("/Users/alex/Documents/Project/Notes", "/Users/alex/Documents"),
        ("/Users/alex/Downloads/", "/Users/alex/Downloads"),
        ("/Users/alex/Library/Mobile Documents/com~apple~CloudDocs/Plans", "/Users/alex/Library/Mobile Documents"),
        ("/Users/alex/Library/CloudStorage/OneDrive-Personal", "/Users/alex/Library/CloudStorage"),
        ("/Users/alex/Library/Containers/com.example.app/Data", "/Users/alex/Library/Containers"),
        ("/Users/alex/Pictures/Photos Library.photoslibrary/originals", "/Users/alex/Pictures/Photos Library.photoslibrary"),
        ("/Volumes/USB Stick/DCIM", "/Volumes/USB Stick"),
        ("/Volumes/Share", "/Volumes/Share"),
        ("/Users/alex/Documents/../Desktop/x", "/Users/alex/Desktop"),
    ])
    func protectedPathsNameTheirRoot(path: String, root: String) {
        #expect(PrivacyProtectedLocations.protectedRoot(of: path, homeDirectory: home) == root)
        #expect(PrivacyProtectedLocations.isProtected(path, homeDirectory: home))
    }

    @Test(arguments: [
        "/Users/alex", "/Users/alex/Projects", "/Users/alex/Desktop Pictures", "/Users/alex/DocumentsArchive",
        "/Users/alex/Pictures", "/Users/alex/Library/Preferences", "/Applications", "/Volumes", "/tmp/x",
        "/Users/other/Documents",
    ])
    func otherPathsAreNotProtected(path: String) {
        #expect(PrivacyProtectedLocations.protectedRoot(of: path, homeDirectory: home) == nil)
    }

    @Test func privateSpellingsCompareLikeTheirShortForm() {
        let home = "/private/var/folders/x/T/home"
        #expect(PrivacyProtectedLocations.protectedRoot(of: "/var/folders/x/T/home/Documents/a", homeDirectory: home) == "/var/folders/x/T/home/Documents")
        #expect(PrivacyProtectedLocations.protectedRoot(of: "/private/var/folders/x/T/home/Desktop", homeDirectory: "/var/folders/x/T/home")
            == "/var/folders/x/T/home/Desktop")
        #expect(PrivacyProtectedLocations.canonicalPath("/private/tmp/a/") == "/tmp/a")
        #expect(PrivacyProtectedLocations.canonicalPath("/private") == "/private")
        #expect(PrivacyProtectedLocations.canonicalPath("/privateer/x") == "/privateer/x")
    }

    /// NAV-151: without Full Disk Access background work leaves protected locations alone; a
    /// protected root the user opened (any folder inside it) may be touched.
    @Test func backgroundAccessFollowsFullDiskAccessAndOpenedRoots() {
        let none = PrivacyProtectedLocations.BackgroundAccess.unprotectedOnly
        #expect(!none.allows("/Users/alex/Documents/Project", homeDirectory: home))
        #expect(!none.allows("/Volumes/USB", homeDirectory: home))
        #expect(none.allows("/Users/alex/Projects", homeDirectory: home))
        #expect(none.allows("/Users/alex", homeDirectory: home))

        let full = PrivacyProtectedLocations.BackgroundAccess.fullDiskAccess
        #expect(full.allows("/Users/alex/Documents/Project", homeDirectory: home))
        #expect(full.allows("/Volumes/USB", homeDirectory: home))

        let opened = PrivacyProtectedLocations.BackgroundAccess(openedRoots: ["/Users/alex/Documents/Project/"])
        #expect(opened.allows("/Users/alex/Documents/Other", homeDirectory: home), "consent covers the whole protected root")
        #expect(!opened.allows("/Users/alex/Desktop", homeDirectory: home))
        #expect(opened.openedRoots == ["/Users/alex/Documents/Project"])
        let volume = PrivacyProtectedLocations.BackgroundAccess(openedRoots: ["/Volumes/USB"])
        #expect(volume.allows("/Volumes/USB/DCIM", homeDirectory: home))
        #expect(!volume.allows("/Volumes/USB2/DCIM", homeDirectory: home))
    }
}
