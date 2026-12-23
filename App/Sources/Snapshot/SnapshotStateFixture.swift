#if !DISTRIBUTION
import AppKit
import Darwin
import ExplorerCore
import Foundation

/// The sample files only one of the states of `--snapshot-state` needs. They are created when the
/// window enters the state, so every other snapshot shows the plain fixture home.
extension SnapshotFixture {
    /// The modification date of the fixture's items.
    private static let referenceDate = Date(timeIntervalSinceReferenceDate: 812_000_000)

    /// The invoice of Downloads that the Two Folders state selects.
    static let newInvoiceName = "Invoice 1004.pdf"

    /// Puts new files into Downloads, and the older invoices as PDF into Documents ▸ Invoices, so the
    /// Two Folders state shows a task: sorting the downloads into their folders. Returns Invoices.
    static func addDownloads(to home: URL) throws -> URL {
        let manager = FileManager.default
        let downloads = home.appending(component: "Downloads", directoryHint: .isDirectory) // posix-name: standard folder name of the fixture
        let invoices = home.appending(path: "Documents/Invoices", directoryHint: .isDirectory)
        for name in [noPreviewName, aliasName, "Notes.txt"] {
            try manager.removeItem(at: downloads.appending(component: name)) // posix-name: fixture file names
        }
        for name in try manager.contentsOfDirectory(atPath: invoices.path) {
            try manager.removeItem(at: invoices.appending(component: name)) // posix-name: fixture file names
        }
        func date(_ url: URL, daysBack: Int) throws {
            let date = referenceDate.addingTimeInterval(TimeInterval(-daysBack * 86_400))
            try manager.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: url.path)
        }
        for (folder, name, daysBack) in [(downloads, newInvoiceName, 1), (downloads, "Invoice 1003.pdf", 8), (invoices, "Invoice 1002.pdf", 31), (invoices, "Invoice 1001.pdf", 62)] {
            let url = folder.appending(component: name) // posix-name: fixture file names
            try writePDF(to: url, text: (name as NSString).deletingPathExtension)
            try date(url, daysBack: daysBack)
        }
        let photo = downloads.appending(component: "Team photo.png") // posix-name: fixture file name
        try writePicture(to: photo, colors: (.systemPink, .systemOrange))
        try date(photo, daysBack: 3)
        for folder in [downloads, invoices] { try date(folder, daysBack: 0) }
        return invoices
    }

    /// The servers of the state ``LaunchArguments/SnapshotState/servers``: two groups and a server
    /// without one. ``SnapshotServerChecker`` answers for them.
    static func servers() -> ServerList {
        // lint:allow sample names a user types, not texts of the app
        let office = ServerGroup(name: "Office"), web = ServerGroup(name: "Web")
        func server(_ name: String, _ address: String, _ system: ServerSystem, _ group: ServerGroup?, _ ways: [ServerWay]) -> ServerEntry {
            ServerEntry(name: name, address: address, system: system, groupID: group?.id, ways: ways)
        }
        return ServerList(groups: [office, web], servers: [
            server("Office PC", "office-pc.local", .windows, office, [ServerWay(kind: .remoteDesktop), ServerWay(kind: .smb, path: "Projects")]),
            server("NAS", "nas.local", .nas, office, [ServerWay(kind: .smb, path: "Media"), ServerWay(kind: .webDAV), ServerWay(kind: .ssh, userName: "admin", port: 2222)]),
            server("Website", "web.example.com", .linux, web, [ServerWay(kind: .ssh, userName: "deploy"), ServerWay(kind: .ftp, path: "htdocs")]),
            server("Backup", "backup.example.com", .linux, web, [ServerWay(kind: .ssh)]),
            server("Mac mini", "mac-mini.local", .mac, nil, [ServerWay(kind: .screenSharing), ServerWay(kind: .smb), ServerWay(kind: .ssh)]),
        ])
    }

    /// The hosts of the SSH import dialog.
    static let sshHosts = [
        SSHConfigHost(alias: "web1", hostName: "web1.example.com", user: "deploy"), SSHConfigHost(alias: "db", hostName: "10.0.8.12", user: "admin", port: 2222),
        SSHConfigHost(alias: "raspberry", hostName: "raspberry.local", user: "pi"),
    ]

    /// The large files of the disk space states below the home folder and their sizes in megabytes.
    /// Files with the same size have the same contents, so they are duplicates of each other.
    static let largeFiles: [(path: String, megabytes: Int64)] = [
        ("Movies/Family/Summer holiday.mov", 486), ("Movies/Family/Birthday.mov", 318), ("Movies/Drone/Lighthouse.mov", 264),
        ("Movies/Drone/Harbor.mov", 141), ("Movies/Time lapse.mov", 96),
        ("Pictures/2025/Panorama.tiff", 148), ("Pictures/2025/Snow.tiff", 67), ("Pictures/2026/Sunset.tiff", 112), ("Pictures/2026/Garden.tiff", 84),
        ("Downloads/Installer.dmg", 236), ("Downloads/Website backup.zip", 128), ("Downloads/Scans 2025.pdf", 42),
        ("Desktop/Handbook.pdf", 58), ("Desktop/Scans 2025.pdf", 42),
        ("Documents/Projects/Website/Website backup.zip", 128), ("Documents/Projects/Handbook/Handbook.pdf", 58), ("Documents/Archive/Scans 2025.pdf", 42),
        ("Music/Recordings/Concert.wav", 172), ("Music/Recordings/Rehearsal.wav", 94), ("Music/Audiobook.m4a", 61),
    ]

    /// Fills the home folder with ``largeFiles`` and removes the unreadable folder, so the disk
    /// space states show a home folder with a few gigabytes. The files are allocated, not
    /// written: that takes no time, and they disappear with the fixture.
    static func addLargeFiles(to home: URL) throws {
        let manager = FileManager.default
        unlock(home: home)
        try manager.removeItem(at: home.appending(component: lockedFolderName, directoryHint: .isDirectory)) // posix-name: fixture folder name
        for (index, file) in largeFiles.enumerated() {
            let url = home.appending(path: file.path)
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try allocateFile(at: url, size: file.megabytes * 1_000_000)
            let date = referenceDate.addingTimeInterval(TimeInterval(-index * 9 * 86_400))
            try manager.setAttributes([.modificationDate: date, .creationDate: date], ofItemAtPath: url.path)
        }
    }

    /// Creates an empty file that occupies `size` bytes on the disk.
    private static func allocateFile(at url: URL, size: Int64) throws {
        let descriptor = open(url.path, O_CREAT | O_WRONLY | O_TRUNC | O_CLOEXEC, 0o644)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        defer { close(descriptor) }
        var request = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE, fst_offset: 0, fst_length: size, fst_bytesalloc: 0)
        guard fcntl(descriptor, F_PREALLOCATE, &request) != -1, ftruncate(descriptor, size) == 0 else { throw CocoaError(.fileWriteOutOfSpace) }
    }

    /// The offer of the compared folders; the right one has more products, a new price and a payment term.
    private static let offer = """
        # Offer 1001

        Website with a shop and a blog

        ## Services

        - Design for desktop and phone
        - Shop with 40 products
        - Blog with comments
        - Training for two people

        ## Price

        The price is 4,800 euros.
        Hosting costs 12 euros per month.

        ## Delivery

        The website goes online on March 14.
        The texts and photos arrive by February 20.

        ## Terms

        This offer is valid until January 31.

        With kind regards
        Alex

        """

    /// Creates two versions of a project in `folder`, "Project" and "Project Backup", with every
    /// kind of difference, and returns them.
    static func makeComparedFolders(in folder: URL) throws -> [URL] {
        let roots = ["Project", "Project Backup"].map { folder.appending(component: $0, directoryHint: .isDirectory) } // posix-name: fixture folder names
        let newOffer = offer.replacingOccurrences(of: "4,800", with: "5,200").replacingOccurrences(of: "40 products", with: "60 products")
            .replacingOccurrences(of: "per month.\n", with: "per month.\nPayment within 30 days.\n")
        let contact = "# Contact\n\nalex@example.com\nMonday to Friday, 9 AM to 5 PM\n"
        let imprint = "# Imprint\n\nWebsite of the sample project.\nResponsible for the contents: Alex\n"
        // The left contents, the right contents, and which side is newer (0 = same date).
        let texts: [(path: String, left: String?, right: String?, newer: Int)] = [
            ("Invoices/Invoice 1001.txt", "Invoice 1001\n", "Invoice 1001\n", 0),
            ("Texts/Offer.md", offer, newOffer, 1), ("Texts/Contact.md", contact + "Phone on request\n", contact, -1), ("Texts/Imprint.md", imprint, imprint, 0),
            ("Notes.txt", nil, "Notes of the first meeting: colors, logo, photos.\n", 0),
            ("Schedule.txt", "Draft in January, launch in March.\n", "Draft in January, launch in April.\n", 0),
        ]
        let pictures: [(path: String, colors: (NSColor, NSColor), isOnBothSides: Bool)] = [
            ("Images/Banner.png", (.systemOrange, .systemPink), false), ("Images/Logo.png", (.systemTeal, .systemIndigo), true),
        ]
        func prepare(_ url: URL) throws {
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        }
        func date(_ url: URL, isNewer: Bool) throws {
            try FileManager.default.setAttributes([.modificationDate: referenceDate.addingTimeInterval(isNewer ? 90_000 : 0)], ofItemAtPath: url.path)
        }
        for (side, root) in roots.enumerated() {
            for text in texts {
                guard let contents = side == 0 ? text.left : text.right else { continue }
                let url = root.appending(path: text.path)
                try prepare(url)
                try Data(contents.utf8).write(to: url)
                try date(url, isNewer: text.newer == (side == 0 ? -1 : 1))
            }
            for picture in pictures where side == 0 || picture.isOnBothSides {
                let url = root.appending(path: picture.path)
                try prepare(url)
                try writePicture(to: url, colors: picture.colors)
                try date(url, isNewer: false)
            }
        }
        return roots
    }
}
#endif
