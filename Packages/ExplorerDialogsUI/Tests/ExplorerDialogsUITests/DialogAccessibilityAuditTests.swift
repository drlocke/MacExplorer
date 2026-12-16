import AppKit
import ExplorerCore
import ExplorerDialogsUITestSupport
import ExplorerFileSystem
import ExplorerModel
import ExplorerModelTestSupport
import ExplorerOperations
import ExplorerSystem
import ExplorerTestSupport
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import ExplorerDialogsUI

/// The accessibility audit of the dialog states of A11Y-G130 (states 11–17) in both languages:
/// no actionable element without a name (A11Y-G060), no hit region under 20 × 20 pt (A11Y-G066)
/// and no clipped label; at the largest app text size (225 %) in German the dialogs grow with
/// their texts instead of clipping them (A11Y-G083). The App's hosted walk repeats it in the
/// running app.
@Suite(.limitedConcurrency, .timeLimit(.suiteTimeLimit))
@MainActor
struct DialogAccessibilityAuditTests {
    /// The issues of every window, keyed by state name; empty when the audit is clean.
    final class Findings {
        var issues: [String: [String]] = [:]
        var audited: [String: Int] = [:]
        /// The long read-only values the walk saw (the Details tab's MIME type).
        var longValues: [String] = []
        /// The disks each volume's Hardware tab listed, keyed by the volume's state name.
        var hardwareRows: [String: Int] = [:]

        func record(_ name: String, _ window: NSWindow, check: (NSWindow) -> [String]) {
            DialogAccessibilityAudit.prepare(window)
            audited[name] = DialogAccessibilityAudit.elements(of: window).filter(\.isActionable).count
            let found = check(window)
            if !found.isEmpty { issues[name, default: []] += found }
        }

        var report: String {
            issues.keys.sorted().map { "\($0):\n  " + (issues[$0] ?? []).joined(separator: "\n  ") }.joined(separator: "\n")
        }
    }

    static let job = progress(.copy, source: "Documents", destination: "Downloads", items: 3)

    /// The startup disk, like "/" in the App's hosted walk.
    static func startupVolume() -> VolumeRecord {
        var record = FakeVolumeEvents.volume(name: "Macintosh HD", mountPoint: "/Volumes/Macintosh HD", uuid: "STARTUP-1", kind: .startup)
        record.bsdName = "disk3s1s1"
        record.capacity = VolumeCapacity(total: 2_000_000_000_000, available: 900_000_000_000, availableForImportantUsage: 950_000_000_000)
        return record
    }

    /// A USB hard disk with a long name next to the internal SSD (the Hardware list's two types).
    static let externalDisk = VolumeDiskFacts(bsdName: "disk6", mediaType: .hardDisk, vendor: "Western Digital", model: "WD Elements 25A3 Portable",
                                              connection: "USB", bus: "IOUSBHostDevice", mediaName: "WD Elements 25A3 Portable Media",
                                              mediaSize: 4_000_787_029_504, isRemovable: false, isInternal: false, smartStatus: .notSupported,
                                              partitionScheme: "GUID_partition_scheme")

    // MARK: States

    /// Replace or Skip Files with one conflict (folder links, ⌘ shortcuts, "?") and File
    /// Conflicts with two (A11Y-G130 states 12 and 13), through the coordinator so the sheets get
    /// the app text size.
    private func auditConflictDialogs(_ fixture: CoordinatorFixture, into findings: Findings, check: (NSWindow) -> [String]) async throws {
        fixture.base.installNavigation()
        let coordinator = fixture.coordinator
        let one = [conflict("Quarterly report.docx", sourceSize: 14_336, remaining: 0)]
        let presented = fixture.host.presentations.count
        let single = Task { await coordinator.resolveConflicts(one, job: Self.job, anchor: fixture.anchor) }
        try await eventuallyOnMain("Replace or Skip Files appears") { fixture.host.presentations.count > presented }
        let replace = try #require(fixture.host.visible.last?.window)
        findings.record("replaceOrSkip", replace, check: check)
        let flow = try #require(coordinator.fileOperations.openConflictFlows.values.first)
        let decided = fixture.host.presentations.count
        try #require(flow.replaceOrSkipDialog).choose(.decide)
        try await eventuallyOnMain("File Conflicts appears") { fixture.host.presentations.count > decided }
        let conflicts = try #require(fixture.host.visible.last?.window)
        findings.record("fileConflicts", conflicts, check: check)
        single.cancel()
        _ = await single.value

        let many = [conflict("a.txt", remaining: 4), conflict("b.txt", remaining: 4)]
        let before = fixture.host.presentations.count
        let batch = Task { await coordinator.resolveConflicts(many, job: Self.job, anchor: fixture.anchor) }
        try await eventuallyOnMain("Replace or Skip Files for two files appears") { fixture.host.presentations.count > before }
        findings.record("replaceOrSkip.many", try #require(fixture.host.visible.last?.window), check: check)
        batch.cancel()
        _ = await batch.value
        for presentation in fixture.host.visible { presentation.window.close() }
    }

    /// The File Operations window compact and expanded, with a running, a paused and an error
    /// row (A11Y-G130 state 14).
    private func auditFileOperations(_ fixture: CoordinatorFixture, into findings: Findings, check: (NSWindow) -> [String]) async throws {
        fixture.base.installNavigation()
        fixture.base.environment.sourceFolderOfJob = { _ in fixture.base.url("Documents") }
        let dialogs = fixture.coordinator.fileOperations
        let window = dialogs.operationsWindow
        let running = try await fixture.base.submit(progress(items: 5, bytes: 10_000, doneBytes: 4_500, speed: 1_000_000), destination: fixture.base.url("Downloads"))
        let paused = try await fixture.base.submit(progress(.move, items: 2, bytes: 100, doneBytes: 45, phase: .paused), destination: fixture.base.url("Backup"))
        let failing = try await fixture.base.submit(progress(items: 4, done: 1), destination: fixture.base.url("Archive"))
        let job = try #require(fixture.base.center.job(failing)?.progress)
        let failure = FileOperationRowAcceptanceTests.readFailed
        let recovery = Task { await dialogs.recover(from: failure, job: job, anchor: DialogAnchor(jobID: failing)) }
        try await eventuallyOnMain("the error waits in its row") { dialogs.openErrorDialogs[failing] != nil }
        fixture.coordinator.showFileOperations()
        window.update()
        try await eventuallyOnMain("three rows") { window.rowViews.count == 3 }
        window.update()
        findings.record("fileOperations.compact", window.panel, check: check)
        window.model.showsMoreDetails = true
        window.update()
        findings.record("fileOperations.expanded", window.panel, check: check)
        window.model.showsMoreDetails = false
        _ = (running, paused)
        if let skip = window.rowViews[failing]?.errorButtons["skip"] { skip.performClick(nil) } else { recovery.cancel() }
        _ = await recovery.value
        for presentation in fixture.host.visible { presentation.window.close() }
    }

    /// Choose Details (state 16) and the Move-to folder picker (state 17).
    private func auditSheets(_ fixture: CoordinatorFixture, into findings: Findings, check: (NSWindow) -> [String]) async throws {
        let coordinator = fixture.coordinator
        let columns = [ColumnSetting(.name, width: 250), ColumnSetting(.dateModified, width: 130), ColumnSetting(.size, width: 90)]
        let request = ChooseDetailsRequest(location: .folder(fixture.base.url("Documents")), columns: columns)
        let presented = fixture.host.presentations.count
        let details = Task { await coordinator.chooseDetails(request, anchor: fixture.anchor) }
        try await eventuallyOnMain("Choose Details appears") { fixture.host.presentations.count > presented }
        findings.record("chooseDetails", try #require(fixture.host.visible.last?.window), check: check)
        details.cancel()
        _ = await details.value

        fixture.base.fakes.fileSystem.addFolder(fixture.base.url("Documents/Audit").path(percentEncoded: false))
        let picker = FolderPickerRequest(purpose: .moveTo, itemCount: 1, initialFolder: fixture.base.url("Documents"), itemName: "Quarterly report.docx")
        let before = fixture.host.presentations.count
        let choose = Task { await coordinator.chooseFolder(picker, anchor: fixture.anchor) }
        try await eventuallyOnMain("the folder picker appears") { fixture.host.presentations.count > before }
        let pickerWindow = try #require(fixture.host.visible.last?.window)
        await fixture.base.settle()
        findings.record("folderPicker", pickerWindow, check: check)
        choose.cancel()
        _ = await choose.value
        for presentation in fixture.host.visible { presentation.window.close() }
    }

    /// Every tab of Properties (state 11): a document (General, Security, Details, Previous
    /// Versions), a folder (Sharing, Customize), an alias (Alias), a disk image and the startup
    /// disk (General, Tools, Hardware with its disks listed, as the App's hosted walk shows "/").
    private func auditProperties(_ fixture: PropertiesFixture, into findings: Findings, check: (NSWindow) -> [String]) async throws {
        let document = fixture.file("Documents/Audit/Quarterly report.docx", size: 14_336, typeDescription: "Microsoft Word document")
        // The Details tab shows the long MIME type of a Word document (A11Y-G083).
        if var item = try? await fixture.fileSystem.item(at: document) {
            item.contentType = UTType(filenameExtension: "docx")
            fixture.fileSystem.add(item)
        }
        let folder = fixture.folder("Documents/Audit")
        let alias = fixture.file("Desktop/Quarterly report alias", kind: .alias)
        fixture.dataSource.setAlias(AliasFacts(original: document, info: LinkResolver.AliasTargetInfo(targetPath: document.path), needsMount: false),
                                    for: alias)
        let volume = VolumePropertiesTests.volume()
        let startup = Self.startupVolume()
        fixture.dataSource.setDisks([VolumeTabsTests.imageDisk], for: volume)
        fixture.dataSource.setDisks([VolumeTabsTests.ssd, Self.externalDisk], for: startup)
        try await fixture.setVolumes([volume, startup])
        for record in [volume, startup] { fixture.fileSystem.addFolder(record.mountPoint.path(percentEncoded: false)) }
        for (name, url) in [("document", document), ("folder", folder), ("alias", alias), ("volume", volume.mountPoint), ("startup", startup.mountPoint)] {
            let controller = try await fixture.open([url])
            let window = try #require(controller.window)
            await fixture.base.settle()
            if let hardware = controller.tab(.hardware) as? VolumeHardwareTab {
                await hardware.pendingLoad?.value
                findings.hardwareRows[name] = hardware.tableView.numberOfRows
            }
            // The window sizes itself: after loading, a new text size and More dates/More Info
            // (no test-side relayout, A11Y-G083).
            for id in controller.tabIDs {
                _ = controller.select(id)
                await fixture.base.settle()
                if let general = controller.tab(.general) as? GeneralTab, id == .general {
                    general.moreDates.isExpanded = true
                    general.moreInfo.isExpanded = true
                }
                if let details = controller.tab(.details) as? DetailsTab, id == .details {
                    findings.longValues += details.rows.map(\.value).filter { $0.hasPrefix("application/vnd.openxmlformats") }
                }
                findings.record("properties.\(name).\(id.rawValue)", window, check: check)
            }
            controller.cancel()
        }
    }

    // MARK: Audit (A11Y-G060, A11Y-G066, A11Y-G130)

    @Test(arguments: ["en", "de"]) func theConflictDialogsPassTheAudit(language: String) async throws {
        let fixture = try await CoordinatorFixture.make()
        let findings = Findings()
        try await inLanguage(language) { try await auditConflictDialogs(fixture, into: findings, check: DialogAccessibilityAudit.issues) }
        #expect(findings.issues.isEmpty, "\(language):\n\(findings.report)")
        #expect((findings.audited["replaceOrSkip"] ?? 0) >= 5, "the walk reaches the choices, the links and the buttons")
    }

    @Test(arguments: ["en", "de"]) func theFileOperationsWindowPassesTheAudit(language: String) async throws {
        let fixture = try await CoordinatorFixture.make()
        let findings = Findings()
        try await inLanguage(language) { try await auditFileOperations(fixture, into: findings, check: DialogAccessibilityAudit.issues) }
        #expect(findings.issues.isEmpty, "\(language):\n\(findings.report)")
        #expect((findings.audited["fileOperations.expanded"] ?? 0) >= 8, "the walk reaches the rows' controls")
    }

    @Test(arguments: ["en", "de"]) func chooseDetailsAndTheFolderPickerPassTheAudit(language: String) async throws {
        let fixture = try await CoordinatorFixture.make()
        let findings = Findings()
        try await inLanguage(language) { try await auditSheets(fixture, into: findings, check: DialogAccessibilityAudit.issues) }
        #expect(findings.issues.isEmpty, "\(language):\n\(findings.report)")
        #expect((findings.audited["chooseDetails"] ?? 0) >= 7)
    }

    @Test(arguments: ["en", "de"]) func everyPropertiesTabPassesTheAudit(language: String) async throws {
        let fixture = try await PropertiesFixture.make()
        let findings = Findings()
        try await inLanguage(language) { try await auditProperties(fixture, into: findings, check: DialogAccessibilityAudit.issues) }
        #expect(findings.issues.isEmpty, "\(language):\n\(findings.report)")
        for tab in ["document.general", "document.security", "document.details", "document.previousVersions", "folder.customize", "alias.alias",
                    "volume.general", "volume.tools", "volume.hardware", "startup.general", "startup.tools", "startup.hardware"] {
            #expect(findings.audited["properties.\(tab)"] != nil, "\(tab) is walked")
        }
        #expect(findings.hardwareRows == ["volume": 1, "startup": 2], "the Hardware tabs list their disks")
    }

    /// The form sheets of the layout audit (Connect to Server, Add Network Location, the archive
    /// sheets, New from Template, Choose Details, Batch Rename).
    @Test(arguments: ["en", "de"]) func theFormSheetsPassTheAudit(language: String) {
        let findings = Findings()
        withLanguage(language) {
            for (name, window) in DialogLayoutAuditTests.sheets() {
                findings.record(name, window, check: DialogAccessibilityAudit.issues)
            }
        }
        #expect(findings.issues.isEmpty, "\(language):\n\(findings.report)")
        #expect(findings.audited.count >= 7)
    }

    /// The View Options panel in an icon layout and in Details, and the Gallery's Manage
    /// Collection sheet.
    @Test(arguments: ["en", "de"]) func theViewOptionsPanelAndManageCollectionPassTheAudit(language: String) async throws {
        let fixture = try await CoordinatorFixture.make()
        fixture.base.app.dialogs = RecordingDialogPresenter()
        let findings = Findings()
        try await fixture.base.openWindow(at: "Documents")
        let tab = try #require(fixture.base.app.keyWindow?.activeTab)
        await inLanguage(language) {
            let panel = ViewOptionsPanelController(model: ViewOptionsModel(app: fixture.base.app), presenter: RecordingWindowPresenter(),
                                                   openPanels: RecordingOpenPanels())
            tab.updateView { $0.layout = .largeIcons }
            panel.refresh()
            findings.record("viewOptions.icons", panel.panel, check: DialogAccessibilityAudit.issues)
            tab.updateView { $0.layout = .details }
            panel.refresh()
            findings.record("viewOptions.details", panel.panel, check: DialogAccessibilityAudit.issues)
            let sheet = ManageCollectionSheet(model: ManageCollectionModel(folders: [fixture.base.url("Pictures")], homeDirectory: fixture.base.app.homeDirectory) {
                $0.lastPathComponent
            }, chooser: RecordingFolderChooser())
            findings.record("manageCollection", sheet.window, check: DialogAccessibilityAudit.issues)
        }
        #expect(findings.issues.isEmpty, "\(language):\n\(findings.report)")
        #expect((findings.audited["viewOptions.details"] ?? 0) >= 8)
    }

    // MARK: 225 % in German (A11Y-G083)

    /// No text that does not fit (by the App review's rules: buttons, truncation without a
    /// tooltip, wrapped labels without the height, tab titles, placeholders) and no overlapping
    /// controls.
    static func growthIssues(_ window: NSWindow) -> [String] {
        DialogAccessibilityAudit.clippedTexts(in: window).map { "clipped: \($0)" } + DialogAccessibilityAudit.overlaps(in: window).map { "overlap: \($0)" }
    }

    @Test func theDialogsGrowAtTheLargestTextSizeInGerman() async throws {
        let findings = Findings()
        let coordinator = try await CoordinatorFixture.make()
        try await coordinator.base.set(2.25, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain { coordinator.base.environment.textScaling.factor == 2.25 }
        let properties = try await PropertiesFixture.make()
        try await properties.base.set(2.25, for: AppSettings.Keys.accessibilityTextSize)
        try await eventuallyOnMain { properties.base.environment.textScaling.factor == 2.25 }
        try await inLanguage("de") {
            try await auditConflictDialogs(coordinator, into: findings, check: Self.growthIssues)
            try await auditSheets(coordinator, into: findings, check: Self.growthIssues)
            try await auditFileOperations(coordinator, into: findings, check: Self.growthIssues)
            try await auditProperties(properties, into: findings, check: Self.growthIssues)
        }
        #expect(findings.issues.isEmpty, "de 225 %:\n\(findings.report)")
        #expect(!findings.longValues.isEmpty, "the Details tab showed the Word document's long MIME type")
        #expect(findings.hardwareRows == ["volume": 1, "startup": 2], "the Hardware tabs list their disks (“Solid-State-Laufwerk (SSD)”)")
    }

    // MARK: German double length (MAC-G088)

    /// Doubles every text of a window once (`-NSDoubleLocalizedStrings YES` doubles them as they
    /// are created) and sizes the window again, as it sizes itself for its strings.
    @MainActor
    final class Doubler {
        private var doubled = Set<ObjectIdentifier>()

        func issues(_ window: NSWindow) -> [String] {
            guard let content = window.contentView else { return ["no content"] }
            if doubled.insert(ObjectIdentifier(window)).inserted {
                DialogAccessibilityAudit.doubleTexts(in: content)
                if let controller = window.windowController as? PropertiesWindowController {
                    controller.updateTabViewSize()
                } else {
                    SheetBuilder.fitToContent(window)
                }
                DialogAccessibilityAudit.prepare(window)
            }
            return DialogAccessibilityAuditTests.growthIssues(window)
        }
    }

    /// MAC-G088: in German double length Choose Details (its Move Up, Move Down, Show and Hide
    /// buttons, long property names), the folder picker and every Properties tab fit their texts;
    /// what is still too long truncates with its full text as tooltip.
    @Test func theDialogsFitGermanDoubleLength() async throws {
        let findings = Findings()
        let coordinator = try await CoordinatorFixture.make()
        let properties = try await PropertiesFixture.make()
        let doubler = Doubler()
        try await inLanguage("de") {
            try await auditSheets(coordinator, into: findings, check: doubler.issues)
            try await auditProperties(properties, into: findings, check: doubler.issues)
        }
        #expect(findings.issues.isEmpty, "de double length:\n\(findings.report)")
        #expect(findings.audited["chooseDetails"] != nil && findings.audited["folderPicker"] != nil)
    }

    /// The long German property names of Choose Details truncate with their full name as tooltip
    /// in a list that is too narrow for them (German double length, 225 %).
    @Test func aLongPropertyNameTruncatesWithItsNameAsTooltip() throws {
        try withLanguage("de") {
            let columns = [ColumnSetting(.name, width: 250), ColumnSetting(.dateModified, width: 130)]
            let sheet = ChooseDetailsSheet(request: ChooseDetailsRequest(location: .folder(URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory)),
                                                                         columns: columns))
            sheet.setSearchText("Anzahl ausgeblendeter")
            let content = try #require(sheet.window.contentView)
            DialogAccessibilityAudit.prepare(sheet.window)
            DialogAccessibilityAudit.doubleTexts(in: content)
            SheetBuilder.fitToContent(sheet.window)
            DialogAccessibilityAudit.prepare(sheet.window)
            let boxes = content.allSubviews.compactMap { $0 as? TruncatingCheckbox }
            let box = try #require(boxes.first { $0.title.hasPrefix("Anzahl ausgeblendeter Folien") }, "\(sheet.visibleTitles)")
            #expect(box.isTruncated, "the doubled name does not fit the list")
            #expect(box.toolTip == box.title, "the tooltip shows it whole")
            #expect(DialogAccessibilityAudit.clippedTexts(in: sheet.window).isEmpty, "\(DialogAccessibilityAudit.clippedTexts(in: sheet.window))")
            sheet.setSearchText("")
            DialogAccessibilityAudit.prepare(sheet.window)
            let name = try #require(content.allSubviews.compactMap { $0 as? TruncatingCheckbox }.first { $0.title == "Name" })
            #expect(!name.isTruncated && name.toolTip == nil, "a name that fits has no tooltip")
        }
    }

    // MARK: Controls (A11Y-G060, A11Y-G066)

    /// A window that holds `view` at its fitting size.
    private func host(_ view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 120), styleMask: [.titled], backing: .buffered, defer: true)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 120))
        window.contentView = content
        view.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(view)
        NSLayoutConstraint.activate([view.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 10),
                                     view.topAnchor.constraint(equalTo: content.topAnchor, constant: 10)])
        DialogAccessibilityAudit.prepare(window)
        return window
    }

    @Test func aDisclosureRowIsOneNamedTriangleAsLargeAsTheRow() throws {
        let row = DisclosureRow(title: "More details", identifier: "test.moreDetails")
        var states: [Bool] = []
        row.onToggle = { states.append($0) }
        let window = host(row)
        let actionable = DialogAccessibilityAudit.elements(of: window).filter(\.isActionable)
        #expect(actionable.count == 1, "the title is part of the triangle, not a second button: \(actionable.map(\.summary))")
        let triangle = try #require(actionable.first)
        #expect(triangle.role == .disclosureTriangle)
        #expect(triangle.name == "More details")
        #expect(triangle.frame.height >= 20, "the hit region is at least 20 pt high")
        #expect(triangle.frame.width >= row.titleButton.frame.maxX - 1, "the hit region covers the title")
        row.setTitle("Fewer details")
        #expect(DialogAccessibilityAudit.elements(of: window).filter(\.isActionable).first?.name == "Fewer details", "the name follows the title")
        row.titleButton.performClick(nil)
        #expect(states == [true], "the title toggles the group")
        row.triangle.performClick(nil)
        #expect(states == [true, false])
        let point = row.convert(NSPoint(x: row.bounds.maxX - 1, y: row.bounds.midY), to: nil)
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        row.mouseDown(with: click)
        #expect(states == [true, false, true], "a click anywhere on the row toggles it")
        #expect(row.isExpanded)
    }

    @Test func textLinksAreNamedLinksWithTargetsOfAtLeastTwentyPoints() throws {
        let text = "Copying 3 items from Documents to Downloads"
        let documents = URL(filePath: "/Users/alex/Documents", directoryHint: .isDirectory)
        let range = (text as NSString).range(of: "Documents")
        let label = LinkLabel(text: text, links: [(range, documents)], font: .systemFont(ofSize: NSFont.smallSystemFontSize), color: .labelColor, width: 360)
        var opened: [URL] = []
        label.onLink = { opened.append($0) }
        let window = host(label)
        let links = DialogAccessibilityAudit.elements(of: window).filter { $0.role == .link }
        #expect(links.map(\.name) == ["Documents"])
        let link = try #require(links.first)
        #expect(link.frame.width >= 20 && link.frame.height >= 20, "\(link.frame)")
        #expect((link.object as? NSAccessibilityElement)?.accessibilityPerformPress() == true)
        #expect(opened == [documents], "pressing the link opens its folder")
        #expect(DialogAccessibilityAudit.smallHitRegions(in: window).isEmpty)
    }

    @Test func theWidthStepperIsOneNamedIncrementor() throws {
        let stepper = DialogStepper()
        stepper.minValue = 20
        stepper.maxValue = 2_000
        stepper.increment = 10
        stepper.doubleValue = 100
        stepper.setAccessibleName("Width of selected column")
        let window = host(stepper)
        let actionable = DialogAccessibilityAudit.elements(of: window).filter(\.isActionable)
        #expect(actionable.map(\.role) == [.incrementor], "no unnamed 12-pt arrow buttons: \(actionable.map(\.summary))")
        #expect(actionable.first?.name == "Width of selected column")
        #expect(DialogAccessibilityAudit.smallHitRegions(in: window).isEmpty)
        #expect(stepper.intrinsicContentSize.width >= 20 && stepper.intrinsicContentSize.height >= 20)
    }

    @Test func iconButtonsAndLinkButtonsAreAtLeastTwentyPoints() {
        let lock = NSButton(image: NSImage(systemSymbolName: "lock", accessibilityDescription: nil) ?? NSImage(), target: nil, action: nil)
        lock.bezelStyle = .smallSquare
        lock.setAccessibleName("Click the lock to make changes")
        sizeToHitTarget(lock)
        let link = LinkButton(title: "Remove Properties and Personal Information", identifier: "test.link", help: nil, target: nil, action: nil)
        let stack = NSStackView(views: [lock, link])
        let window = host(stack)
        #expect(DialogAccessibilityAudit.smallHitRegions(in: window).isEmpty, "\(DialogAccessibilityAudit.smallHitRegions(in: window))")
        #expect(DialogAccessibilityAudit.unnamedControls(in: window).isEmpty)
        #expect(DialogAccessibilityAudit.elements(of: window).contains { $0.name == "Click the lock to make changes" },
                "the icon-only button is named through its cell, not by its image")
    }

    // MARK: The audit itself

    @Test func theAuditReportsUnnamedSmallAndClippedControls() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        window.contentView = content
        let triangle = NSButton(title: "", target: nil, action: nil)
        triangle.bezelStyle = .disclosure
        triangle.setButtonType(.pushOnPushOff)
        triangle.frame = NSRect(x: 10, y: 10, width: 13, height: 13)
        content.addSubview(triangle)
        let label = NSTextField(labelWithString: "Lesen & Schreiben")
        label.lineBreakMode = .byClipping
        label.frame = NSRect(x: 10, y: 40, width: 30, height: 17)
        content.addSubview(label)
        let named = NSButton(title: "OK", target: nil, action: nil)
        named.frame = NSRect(x: 10, y: 80, width: 80, height: 28)
        content.addSubview(named)
        DialogAccessibilityAudit.prepare(window)
        #expect(DialogAccessibilityAudit.unnamedControls(in: window).count == 1, "the unnamed disclosure triangle")
        #expect(DialogAccessibilityAudit.smallHitRegions(in: window).count == 1, "the 13-pt triangle")
        #expect(DialogAccessibilityAudit.clippedLabels(in: window).count == 1, "the clipped label")
        triangle.setAccessibleName("More Info")
        #expect(DialogAccessibilityAudit.unnamedControls(in: window).isEmpty, "a name on the control reaches its cell")
        #expect(DialogAccessibilityAudit.treeIssues(in: window).isEmpty, "AppKit's own controls report the parent that lists them")
    }

    /// The text review finds what the App's localization and display-settings review reports
    /// (MAC-G088, A11Y-G083): a button narrower than its title, a truncated label without a
    /// tooltip, a wrapped label lower than its lines, a cut-off placeholder and a tab bar narrower
    /// than its titles; a truncated label with its text as tooltip is fine.
    @Test func theTextReviewReportsCutOffTexts() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 320), styleMask: [.titled], backing: .buffered, defer: true)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
        window.contentView = content
        let button = NSButton(title: "Ausblenden", target: nil, action: nil)
        button.frame = NSRect(x: 10, y: 10, width: 40, height: 24)
        let truncated = NSTextField(labelWithString: "Anzahl ausgeblendeter Folien")
        truncated.lineBreakMode = .byTruncatingTail
        truncated.allowsExpansionToolTips = false
        truncated.frame = NSRect(x: 10, y: 40, width: 60, height: 17)
        let tipped = NSTextField(labelWithString: "Anzahl Multimediaclips")
        tipped.lineBreakMode = .byTruncatingTail
        tipped.toolTip = tipped.stringValue
        tipped.frame = NSRect(x: 80, y: 40, width: 60, height: 17)
        let wrapped = NSTextField(wrappingLabelWithString: "Freitag, 25. September 2026 um 5:33:20")
        wrapped.frame = NSRect(x: 10, y: 70, width: 80, height: 17)
        let field = NSTextField()
        field.placeholderString = "Tag hinzufügen"
        field.frame = NSRect(x: 10, y: 100, width: 40, height: field.intrinsicContentSize.height)
        let tabs = NSTabView(frame: NSRect(x: 10, y: 140, width: 120, height: 120))
        for title in ["Allgemein", "Sicherheit", "Vorgängerversionen"] {
            let item = NSTabViewItem(identifier: title)
            item.label = title
            item.view = NSView()
            tabs.addTabViewItem(item)
        }
        for view in [button, truncated, tipped, wrapped, field, tabs] as [NSView] { content.addSubview(view) }
        DialogAccessibilityAudit.prepare(window)
        let issues = DialogAccessibilityAudit.clippedTexts(in: window)
        #expect(issues.contains { $0.hasPrefix("button “Ausblenden” needs") }, "\(issues)")
        #expect(issues.contains { $0.hasPrefix("label “Anzahl ausgeblendeter Folien” needs") }, "\(issues)")
        #expect(!issues.contains { $0.contains("Multimediaclips") }, "a truncated label with its tooltip is fine")
        #expect(issues.contains { $0.hasPrefix("label “Freitag, 25. September 2026 um 5:33:20” needs") && $0.contains("height") }, "\(issues)")
        #expect(issues.contains { $0.hasPrefix("placeholder “Tag hinzufügen” needs") }, "\(issues)")
        #expect(issues.contains { $0.hasPrefix("tabs “Allgemein | Sicherheit | Vorgängerversionen” need") }, "\(issues)")
        #expect(issues.count == 5, "\(issues)")
    }

    @Test func theAuditReportsElementsWithAnotherParentOrWithoutARole() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: true)
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        window.contentView = content
        let stranger = NSView(frame: NSRect(x: 10, y: 10, width: 40, height: 40))
        content.addSubview(stranger)
        let container = NSView(frame: NSRect(x: 100, y: 10, width: 150, height: 40))
        container.setAccessibilityElement(true)
        container.setAccessibilityRole(.group)
        container.setAccessibilityLabel("Rows")
        content.addSubview(container)
        let misplaced = try #require(NSAccessibilityElement.element(withRole: .button, frame: NSRect(x: 100, y: 10, width: 60, height: 24),
                                                                    label: "Misplaced", parent: stranger) as? NSAccessibilityElement)
        let roleless = NSAccessibilityElement()
        roleless.setAccessibilityParent(container)
        roleless.setAccessibilityLabel("Roleless")
        container.setAccessibilityChildren([misplaced, roleless])
        DialogAccessibilityAudit.prepare(window)
        let issues = DialogAccessibilityAudit.treeIssues(in: window)
        #expect(issues.count == 2, "\(issues)")
        #expect(issues.contains { $0.contains("Misplaced") && $0.hasSuffix("reports another parent") }, "\(issues)")
        #expect(issues.contains { $0.contains("Roleless") && $0.hasSuffix("has no role") }, "\(issues)")
        #expect(DialogAccessibilityAudit.issues(in: window).filter { $0.hasPrefix("tree: ") }.count == 2, "the tree rules are part of the audit")
    }
}
