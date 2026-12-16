import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import ExplorerSystem
import Foundation
import UniformTypeIdentifiers

/// The Launch Services calls of Default Apps (DEV-188): `ApplicationService` in production,
/// a recording fake in tests.
public protocol DefaultAppsProviding: Sendable {
    /// The default app of a content type.
    func defaultApplication(for contentType: UTType) async -> ApplicationInfo?
    /// Every app able to open a content type, default first.
    func applications(for contentType: UTType) async -> [ApplicationInfo]
    /// The default handler of a URL scheme.
    func defaultApplication(forURLScheme scheme: String) async -> ApplicationInfo?
    /// Every handler of a URL scheme, default first.
    func applications(forURLScheme scheme: String) async -> [ApplicationInfo]
    /// Makes an app the default for a content type.
    func setDefaultApplication(_ applicationURL: URL, for contentType: UTType) async throws(ExplorerError)
    /// Makes an app the default handler of a URL scheme (http and https show the system's
    /// confirmation).
    func setDefaultApplication(_ applicationURL: URL, forURLScheme scheme: String) async throws(ExplorerError)
}

extension ApplicationService: DefaultAppsProviding {}

/// The state of the Default Apps sheet (DEV-188): a searchable table "Type · Extensions ·
/// Default app" of the common types and a section for the URL schemes (http, https, mailto,
/// ftp, vnc, ssh), each with a pop-up of the capable apps. A change takes effect at once.
@MainActor
public final class DefaultAppsModel {
    /// One row.
    public struct Row: Hashable, Sendable, Identifiable {
        /// What the row sets.
        public enum Target: Hashable, Sendable {
            /// A content type.
            case type(UTType)
            /// A URL scheme.
            case scheme(String)
        }

        /// The target.
        public var target: Target
        /// "PDF document", "https".
        public var title: String
        /// ".pdf", "https:".
        public var extensions: String
        /// The current default app.
        public var defaultApp: ApplicationInfo?
        /// The capable apps, default first.
        public var candidates: [ApplicationInfo]

        public var id: String {
            switch target {
            case .type(let type): "type:" + type.identifier
            case .scheme(let scheme): "scheme:" + scheme
            }
        }
    }

    /// The common types of the table, in table order.
    public nonisolated static let commonTypes: [UTType] = [
        .plainText, .rtf, .pdf, .html, .commaSeparatedText, .json, .xml, .jpeg, .png, .heic, .gif, .tiff, .svg, .mp3, .mpeg4Audio, .wav,
        .mpeg4Movie, .quickTimeMovie, .zip, .diskImage,
    ] + ["net.daringfireball.markdown", "org.openxmlformats.wordprocessingml.document", "org.openxmlformats.spreadsheetml.sheet",
         "org.openxmlformats.presentationml.presentation", "public.shell-script", "public.swift-source"].compactMap { UTType($0) }

    /// The URL schemes of the second section.
    public nonisolated static let schemes = ["http", "https", "mailto", "ftp", "vnc", "ssh"]

    /// The type rows.
    public private(set) var typeRows: [Row] = []
    /// The scheme rows.
    public private(set) var schemeRows: [Row] = []
    /// The search text.
    public var searchText = ""
    /// The error of the last change.
    public private(set) var lastError: String?
    private let provider: any DefaultAppsProviding
    private let types: [UTType]

    /// A model over `provider`; `types` are the table's types.
    public init(provider: any DefaultAppsProviding, types: [UTType] = DefaultAppsModel.commonTypes) {
        self.provider = provider
        self.types = types
    }

    /// Reads the defaults and the capable apps of every row (off the main actor).
    public func load() async {
        var rows: [Row] = []
        for type in types {
            let candidates = await provider.applications(for: type)
            let current = await provider.defaultApplication(for: type)
            rows.append(Row(target: .type(type), title: type.localizedDescription ?? type.identifier,
                            extensions: (type.tags[.filenameExtension] ?? []).prefix(4).map { "." + $0 }.joined(separator: ", "),
                            defaultApp: current, candidates: Self.merged(current, candidates)))
        }
        typeRows = rows
        var schemes: [Row] = []
        for scheme in Self.schemes {
            let candidates = await provider.applications(forURLScheme: scheme)
            let current = await provider.defaultApplication(forURLScheme: scheme)
            schemes.append(Row(target: .scheme(scheme), title: scheme, extensions: scheme + ":", defaultApp: current,
                               candidates: Self.merged(current, candidates)))
        }
        schemeRows = schemes
    }

    private static func merged(_ current: ApplicationInfo?, _ candidates: [ApplicationInfo]) -> [ApplicationInfo] {
        guard let current, !candidates.contains(where: { $0.isSameBundle(as: current) }) else { return candidates }
        return [current] + candidates
    }

    /// The type rows matching the search text (type, extension or app name).
    public var visibleTypeRows: [Row] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return typeRows }
        return typeRows.filter { row in
            [row.title, row.extensions, row.defaultApp?.name ?? ""].contains { $0.localizedCaseInsensitiveContains(query) }
        }
    }

    /// Changes a row's default app; returns whether it took effect.
    @discardableResult
    public func setDefault(_ app: ApplicationInfo, for row: Row) async -> Bool {
        lastError = nil
        do throws(ExplorerError) {
            switch row.target {
            case .type(let type): try await provider.setDefaultApplication(app.url, for: type)
            case .scheme(let scheme): try await provider.setDefaultApplication(app.url, forURLScheme: scheme)
            }
        } catch {
            lastError = error.message
            return false
        }
        if let index = typeRows.firstIndex(where: { $0.id == row.id }) { typeRows[index].defaultApp = app }
        if let index = schemeRows.firstIndex(where: { $0.id == row.id }) { schemeRows[index].defaultApp = app }
        return true
    }
}

/// The Default Apps window (DEV-188, Tools ▸ Default Apps…, Settings ▸ Integrations): the
/// searchable type table and the URL-scheme table, each row with a pop-up of the capable apps;
/// a change takes effect at once. [Done] closes it.
public final class DefaultAppsSheet: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    /// Announcements and refusals (set by the dialog owner).
    public var feedback: DialogFeedback = .none
    /// The model.
    public let model: DefaultAppsModel
    /// The window.
    public let window: DialogWindow
    /// The search field.
    public let searchField = NSSearchField()
    /// The types.
    public let typeTable = NSTableView()
    /// The URL schemes.
    public let schemeTable = NSTableView()
    /// The error of the last change.
    public let problemLabel: NSTextField
    /// [Done].
    public let doneButton: DialogButton
    private var session: DialogSession<Void>?

    /// A window for `model` (load it first).
    public init(model: DefaultAppsModel) {
        self.model = model
        let width: CGFloat = 620
        problemLabel = SheetBuilder.note(width: width, identifier: "defaultApps.problem")
        problemLabel.textColor = .systemRed
        doneButton = DialogButton(spec: DialogButtonSpec(id: "done", title: loc("defaultApps.done"), role: .default), target: nil, action: nil)
        searchField.placeholderString = loc("defaultApps.search")
        searchField.setAccessibleName(loc("defaultApps.search"))
        searchField.setAccessibilityIdentifier("defaultApps.search")
        searchField.translatesAutoresizingMaskIntoConstraints = false
        searchField.widthAnchor.constraint(equalToConstant: 240).isActive = true
        func scroll(_ table: NSTableView, height: CGFloat, label: String, identifier: String) -> NSScrollView {
            for (column, title, columnWidth) in [("type", loc("defaultApps.column.type"), CGFloat(220)),
                                                 ("extensions", loc("defaultApps.column.extensions"), CGFloat(140)),
                                                 ("app", loc("defaultApps.column.app"), width - 390)] {
                let tableColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(column))
                tableColumn.title = title
                tableColumn.width = columnWidth
                table.addTableColumn(tableColumn)
            }
            table.rowHeight = 26
            table.style = .inset
            table.setAccessibleName(label)
            table.setAccessibilityIdentifier(identifier)
            let view = NSScrollView()
            view.documentView = table
            view.hasVerticalScroller = true
            view.borderType = .bezelBorder
            view.translatesAutoresizingMaskIntoConstraints = false
            view.widthAnchor.constraint(equalToConstant: width).isActive = true
            view.heightAnchor.constraint(equalToConstant: height).isActive = true
            return view
        }
        let types = scroll(typeTable, height: 260, label: loc("defaultApps.typesLabel"), identifier: "defaultApps.types")
        let schemes = scroll(schemeTable, height: 180, label: loc("defaultApps.schemesLabel"), identifier: "defaultApps.schemes")
        let heading = FormGridView.heading(loc("defaultApps.title"))
        let intro = FormGridView.note(loc("defaultApps.intro"), width: width)
        let schemeHeading = FormGridView.heading(loc("defaultApps.schemesHeading"))
        let buttons = SheetBuilder.buttonRow([doneButton], width: width)
        let content = SheetBuilder.content([heading, intro, searchField, types, schemeHeading, schemes, problemLabel, buttons])
        window = SheetBuilder.window(content: content, title: loc("defaultApps.title"), cancelButton: doneButton, initialFirstResponder: searchField)
        super.init()
        for table in [typeTable, schemeTable] {
            table.dataSource = self
            table.delegate = self
        }
        searchField.delegate = self
        searchField.target = self
        searchField.action = #selector(searchChanged(_:))
        doneButton.target = self
        doneButton.action = #selector(donePressed(_:))
        reload()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { nil }

    /// Shows the window until [Done].
    public func run(host: any DialogPresentationHost, placement: DialogPlacement) async {
        let session = DialogSession<Void>(window: window, host: host, placement: placement)
        self.session = session
        await session.run(cancelResult: ())
    }

    /// Re-reads the rows into the tables.
    public func reload() {
        typeTable.reloadData()
        schemeTable.reloadData()
        problemLabel.stringValue = model.lastError ?? ""
        problemLabel.isHidden = model.lastError == nil
    }

    private func rows(of tableView: NSTableView) -> [DefaultAppsModel.Row] {
        tableView === schemeTable ? model.schemeRows : model.visibleTypeRows
    }

    /// The app pop-up of a row (tests).
    public func popUp(forRow index: Int, in tableView: NSTableView) -> NSPopUpButton? {
        tableView.view(atColumn: 2, row: index, makeIfNecessary: true) as? NSPopUpButton
    }

    // MARK: Table

    public func numberOfRows(in tableView: NSTableView) -> Int { rows(of: tableView).count }

    public func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row index: Int) -> NSView? {
        let rows = rows(of: tableView)
        guard rows.indices.contains(index) else { return nil }
        let row = rows[index]
        switch tableColumn?.identifier.rawValue {
        case "app":
            let popUp = NSPopUpButton(frame: .zero, pullsDown: false)
            popUp.controlSize = .small
            popUp.autoenablesItems = false
            for app in row.candidates { SheetBuilder.addItem(app.name, identifier: app.id, to: popUp) }
            if row.candidates.isEmpty { SheetBuilder.addItem(loc("defaultApps.none"), identifier: "", to: popUp, enabled: false) }
            if let current = row.defaultApp { SheetBuilder.select(current.id, in: popUp) }
            popUp.setAccessibleName(loc("defaultApps.appLabel \(row.title)"))
            popUp.identifier = NSUserInterfaceItemIdentifier(row.id)
            popUp.target = self
            popUp.action = #selector(appChosen(_:))
            return popUp
        case "extensions":
            let label = NSTextField(labelWithString: row.extensions)
            label.textColor = .secondaryLabelColor
            label.lineBreakMode = .byTruncatingTail
            return label
        default:
            let label = NSTextField(labelWithString: row.title)
            label.lineBreakMode = .byTruncatingTail
            return label
        }
    }

    // MARK: Actions

    @objc private func appChosen(_ sender: NSPopUpButton) {
        guard let rowID = sender.identifier?.rawValue, let appID = SheetBuilder.selectedIdentifier(of: sender) else { return }
        Task { await choose(appID: appID, forRow: rowID) }
    }

    /// Sets the default app of a row (the pop-up's choice).
    public func choose(appID: String, forRow rowID: String) async {
        guard let row = (model.typeRows + model.schemeRows).first(where: { $0.id == rowID }),
              let app = row.candidates.first(where: { $0.id == appID }) else { return }
        if await model.setDefault(app, for: row) {
            feedback.announce(loc("defaultApps.changed \(row.title) \(app.name)"))
        } else if let error = model.lastError {
            feedback.refuse(error)
        }
        reload()
    }

    public func controlTextDidChange(_ obj: Notification) {
        searchChanged(searchField)
    }

    @objc private func searchChanged(_ sender: Any?) {
        model.searchText = searchField.stringValue
        typeTable.reloadData()
    }

    @objc private func donePressed(_ sender: Any?) {
        session?.finish(())
    }
}

extension DialogCoordinator {
    /// Tools ▸ Default Apps… (DEV-188): reads the defaults and shows the window; returns when
    /// it is closed. `provider` is Launch Services (`ApplicationService`) by default.
    public func showDefaultApps(provider: any DefaultAppsProviding = ApplicationService()) async {
        let model = DefaultAppsModel(provider: provider)
        await model.load()
        let sheet = DefaultAppsSheet(model: model)
        sheet.feedback = DialogFeedback(environment: environment)
        currentDefaultAppsSheet = sheet
        environment.announce(sheet.window.title, .medium)
        await sheet.run(host: host, placement: .window)
    }
}
