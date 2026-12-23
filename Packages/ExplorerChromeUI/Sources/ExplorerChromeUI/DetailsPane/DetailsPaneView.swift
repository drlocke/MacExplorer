import AppKit
import ExplorerCore
import ExplorerDesign
import ExplorerModel
import SwiftUI

/// The header thumbnail: ExplorerDesign's item icon view (Quick Look thumbnail, icon while
/// loading or when there is none, badges; PANE-070, PANE-080).
struct DetailsThumbnail: NSViewRepresentable {
    let item: FileItem
    let size: CGFloat
    let imageProvider: (any ItemImageProviding)?
    let environment: AccessibilityEnvironment

    func makeNSView(context: Context) -> ItemIconView {
        let view = ItemIconView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: ItemIconView, context: Context) {
        view.imageProvider = imageProvider
        view.environment = environment
        let content = ItemIconContent(item: item, iconSize: size, requestsThumbnail: imageProvider != nil)
        if view.content?.item != item || view.content?.iconSize != size { view.configure(content) }
    }
}

/// Lays subviews out in centred rows that wrap when the pane is too narrow (the action
/// buttons; mirrored in right-to-left layouts by SwiftUI).
struct DetailsFlowLayout: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    /// A subview's size: its ideal size, or, when that is wider than a row (a button at a large
    /// text size in a narrow pane), its size at the row's width (the title then shrinks to fit
    /// instead of being clipped by the pane, A11Y-G083).
    private func size(of subview: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard ideal.width > width, width.isFinite else { return ideal }
        let fitted = subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
        return CGSize(width: min(fitted.width, width), height: fitted.height)
    }

    /// The rows of subview indices and their sizes for a width.
    private func rows(for subviews: Subviews, width: CGFloat) -> [(indices: [Int], width: CGFloat, height: CGFloat)] {
        var rows: [(indices: [Int], width: CGFloat, height: CGFloat)] = []
        var current: (indices: [Int], width: CGFloat, height: CGFloat) = ([], 0, 0)
        for (index, subview) in subviews.enumerated() {
            let size = size(of: subview, width: width)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if !current.indices.isEmpty, needed > width {
                rows.append(current)
                current = ([index], size.width, size.height)
            } else {
                current = (current.indices + [index], needed, max(current.height, size.height))
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let rows = rows(for: subviews, width: width)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        let widest = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width ?? widest, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(for: subviews, width: bounds.width) {
            var x = bounds.minX + max(0, (bounds.width - row.width) / 2)
            for index in row.indices {
                let size = size(of: subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }
}

/// Five clickable stars; VoiceOver reads a slider "Rating, 3 stars" / „Bewertung, 3 Sterne“
/// that the arrow keys adjust (PANE-075, PANE-167, A11Y-G016).
struct DetailsRatingView: View {
    let stars: Int
    let isEditable: Bool
    let onChange: (Int) -> Void

    /// The slider's label ("Rating" / „Bewertung“).
    static var accessibilityLabel: String { loc("detailsPane.rating.label") }

    /// The slider's value ("3 stars" / „3 Sterne“).
    static func accessibilityValue(_ stars: Int) -> String {
        ValueFormatter(options: .init(locale: LocalizationOverride.formattingLocale)).ratingString(stars)
    }

    /// The value after an adjustment (↑/→ one star more, ↓/← one less, 0…5).
    static func adjusted(_ stars: Int, increment: Bool) -> Int {
        increment ? min(5, stars + 1) : max(0, stars - 1)
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(1...5, id: \.self) { index in
                Image(systemName: index <= stars ? "star.fill" : "star")
                    .foregroundStyle(index <= stars ? Color.accentColor : Color.secondary)
                    .onTapGesture { if isEditable { onChange(index == stars ? 0 : index) } }
            }
        }
        .accessibilityRepresentation {
            Slider(value: Binding(get: { Double(stars) }, set: { value in
                if isEditable { onChange(min(5, max(0, Int(value.rounded())))) }
            }), in: 0...5, step: 1) {
                Text(Self.accessibilityLabel)
            }
            .accessibilityValue(Text(Self.accessibilityValue(stars)))
            .disabled(!isEditable)
        }
        .accessibilityAdjustableAction { direction in
            guard isEditable else { return }
            switch direction {
            case .increment: onChange(Self.adjusted(stars, increment: true))
            case .decrement: onChange(Self.adjusted(stars, increment: false))
            @unknown default: break
            }
        }
    }
}

/// One tag of the Tags row: its colour dot and name, one VoiceOver element per tag
/// ("Work, tag", A11Y-G016).
struct DetailsTagView: View {
    let tag: FinderTag

    /// The spoken label of a tag.
    static func accessibilityLabel(of tag: FinderTag) -> String { loc("detailsPane.tag.label \(tag.name)") }

    var body: some View {
        HStack(spacing: 4) {
            Circle().fill(Color(nsColor: tag.color.systemColor ?? .secondaryLabelColor)).frame(width: 8, height: 8)
            Text(tag.name)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(Self.accessibilityLabel(of: tag)))
    }
}

/// Where the details pane drew its header, in the coordinates of its scrolled content (the
/// pane's top-left coordinates while it is not scrolled), updated after every layout: the thumbnail area (the thumbnail
/// or the fan of a multiple selection with their badges, clipped to it), the name and the
/// type/size line. Layout checks read it to prove that the lines stay clear of the thumbnail at
/// every pane width and text size (PANE-070); SwiftUI's own accessibility tree cannot be walked
/// from inside the process.
@MainActor
final class DetailsHeaderLayout {
    /// The thumbnail area.
    fileprivate(set) var thumbnailArea: CGRect = .zero
    /// The name.
    fileprivate(set) var name: CGRect = .zero
    /// The type/size line (`.zero` without one).
    fileprivate(set) var subtitle: CGRect = .zero
    /// The action buttons (Open, Share…, Quick Look, Properties…) by command.
    fileprivate(set) var actionButtons: [CommandID: CGRect] = [:]
    /// Save and Cancel while values are edited, by their identifiers ("save", "cancel").
    fileprivate(set) var editButtons: [String: CGRect] = [:]
}

/// The details pane (PANE-069 … PANE-079): header with thumbnail, name and subtitle, the
/// action buttons, the property sections with editable values and Save / Cancel, the sharing
/// status, the related items. All strings come from ``DetailsPaneModel``'s content.
struct DetailsPaneView: View {
    let model: DetailsPaneModel
    let imageProvider: (any ItemImageProviding)?
    let environment: AccessibilityEnvironment
    let pasteboard: NSPasteboard
    /// The app's text size (A11Y-G081); `nil` draws at 100 %.
    var textScale: TextScale?
    /// Receives the header's frames (layout checks); `nil` reports nothing.
    var headerLayout: DetailsHeaderLayout?
    /// Converts a frame of the global SwiftUI space to window coordinates (the Share anchor).
    let anchor: (CGRect) -> CGRect?
    @State private var shareFrame: CGRect = .zero

    /// A system font scaled with the app's text size (13 pt titles, 12 pt values, 11 pt
    /// section headings at 100 %).
    private func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: (size * CGFloat(textScale?.factor ?? 1)).rounded(), weight: weight)
    }

    /// The title size of the push buttons (11 pt at 100 %, A11Y-G081).
    private var buttonFontSize: CGFloat { ScaledButtonMetrics.fontSize(textScale: textScale?.factor ?? 1) }
    /// The control size that fits that title (small at 100 %).
    private var buttonControlSize: ControlSize { ScaledButtonMetrics.controlSize(fontSize: buttonFontSize) }

    var body: some View {
        let content = model.content
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if content.mode != .empty {
                    header(content)
                    if let matchedIn = content.matchedIn {
                        // "Matched in: Name, Contents" of a search result (SRCH-099).
                        Text(matchedIn)
                            .font(font(12))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .multilineTextAlignment(.center)
                            .accessibilityIdentifier("detailsPane.matchedIn")
                    }
                    if let note = content.cloudNote {
                        Label { Text(note).fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: "icloud") }
                            .font(font(12))
                            .foregroundStyle(.secondary)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("detailsPane.cloudNote")
                    }
                    if !content.actions.isEmpty { actions(content) }
                    if let status = content.sharingStatus {
                        Label { Text(status) } icon: { Image(systemName: "person.2") }
                            .font(font(12))
                            .foregroundStyle(.secondary)
                            .accessibilityElement(children: .combine)
                    }
                    ForEach(content.sections) { section in
                        sectionView(section)
                    }
                    if !content.related.isEmpty || content.originalEmail != nil { related(content) }
                    if model.hasChanges { editButtons }
                    if let error = model.saveError {
                        Text(error)
                            .font(font(12))
                            .foregroundStyle(.red)
                            .accessibilityAddTraits(.isStaticText)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .coordinateSpace(.named(Self.contentSpace))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(loc("detailsPane.accessibility.label")))
        .background(Color(nsColor: .windowBackgroundColor))
    }

    // MARK: Header

    /// The coordinate space of the scrolled content (its top-left corner is the pane's while
    /// the pane is not scrolled), in which ``DetailsHeaderLayout`` reports.
    nonisolated static let contentSpace = "detailsPane.content"

    @ViewBuilder
    private func header(_ content: DetailsPaneContent) -> some View {
        VStack(alignment: .center, spacing: 8) {
            GeometryReader { proxy in
                let edge = Self.thumbnailEdge(for: proxy.size)
                ZStack {
                    if content.header.items.isEmpty, let symbol = content.header.symbolName {
                        Image(systemName: symbol)
                            .resizable()
                            .scaledToFit()
                            .foregroundStyle(Color.accentColor)
                            .frame(width: edge * 0.45, height: edge * 0.45)
                    } else if content.mode == .multiple {
                        ForEach(Array(content.header.items.prefix(3).enumerated()), id: \.offset) { index, item in
                            DetailsThumbnail(item: item, size: edge * 0.6, imageProvider: imageProvider, environment: environment)
                                .frame(width: edge * 0.6, height: edge * 0.6)
                                .rotationEffect(.degrees(Double(index - 1) * (environment.reducesMotion ? 0 : 8)))
                                .offset(x: CGFloat(index - 1) * edge * 0.12)
                        }
                    } else if let item = content.header.items.first {
                        if imageProvider != nil {
                            DetailsThumbnail(item: item, size: edge, imageProvider: imageProvider, environment: environment)
                                .frame(width: edge, height: edge)
                        } else {
                            // Without the app's image provider (previews, tests) a kind symbol stands in.
                            Image(systemName: Self.fallbackSymbol(for: item))
                                .resizable()
                                .scaledToFit()
                                .foregroundStyle(.secondary)
                                .frame(width: edge * 0.4, height: edge * 0.4)
                        }
                    }
                }
                .frame(width: proxy.size.width, height: edge)
                // Badges and the fan of a multiple selection stay inside the thumbnail area, so
                // nothing is drawn over the name and the type line below.
                .clipped()
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.contentSpace)) } action: { [headerLayout] frame in
                    headerLayout?.thumbnailArea = frame
                }
            }
            .frame(height: Self.thumbnailAreaHeight)
            .accessibilityHidden(true)
            Text(content.header.title)
                .font(font(13, weight: .semibold))
                .multilineTextAlignment(.center)
                .textSelection(.enabled)
                .lineLimit(3)
                .onTapGesture(count: 2) { model.beginRename() }
                .accessibilityAddTraits(.isHeader)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.contentSpace)) } action: { [headerLayout] frame in
                    headerLayout?.name = frame
                }
            if let subtitle = content.header.subtitle {
                Text(subtitle)
                    .font(font(12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.contentSpace)) } action: { [headerLayout] frame in
                        headerLayout?.subtitle = frame
                    }
            }
        }
        .frame(maxWidth: .infinity)
    }

    /// The height of the header's thumbnail area; the name and the subtitle follow below it.
    static let thumbnailAreaHeight: CGFloat = 160

    /// The edge of the header thumbnail in an area of `size`: at most 220 pt and never taller
    /// or wider than the area, so the thumbnail (and its badges) never reaches the name and the
    /// type line below it at any pane width or text size.
    static func thumbnailEdge(for size: CGSize) -> CGFloat {
        max(0, min(size.width, size.height, 220))
    }

    /// The symbol of an item without a thumbnail provider.
    static func fallbackSymbol(for item: FileItem) -> String {
        switch item.kind {
        case .folder, .archiveFolder: "folder"
        case .volume: "externaldrive"
        case .package: "shippingbox"
        case .alias, .symlink: "arrowshape.turn.up.right"
        default: "doc"
        }
    }

    // MARK: Actions

    private func actions(_ content: DetailsPaneContent) -> some View {
        // The buttons keep their full titles and wrap onto a second line in narrow panes
        // („Eigenschaften …“ never truncates); a title wider than the whole pane (225 % in the
        // narrowest pane) shrinks to fit rather than being clipped.
        DetailsFlowLayout(spacing: 6, lineSpacing: 6) {
            ForEach(content.actions) { action in
                Button {
                    model.perform(action.command, anchorRect: action.command == .shareShare ? anchor(shareFrame) : nil)
                } label: {
                    // The title follows the app's text size (set on the text itself: a bordered
                    // button style gives its label the control size's font); the control size
                    // grows with it, so the bezel never clips a scaled title (A11Y-G081).
                    Text(action.title).font(.system(size: buttonFontSize)).lineLimit(1).minimumScaleFactor(0.5)
                }
                .disabled(!action.isEnabled)
                .controlSize(buttonControlSize)
                .help(action.toolTip ?? action.title)
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.contentSpace)) } action: { [headerLayout] frame in
                    headerLayout?.actionButtons[action.command] = frame
                }
                .background {
                    if action.command == .shareShare {
                        GeometryReader { proxy in
                            Color.clear
                                .onAppear { shareFrame = proxy.frame(in: .global) }
                                .onChange(of: proxy.frame(in: .global)) { _, frame in shareFrame = frame }
                        }
                    }
                }
                .accessibilityIdentifier("detailsPane.action.\(action.command.rawValue)")
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Sections

    private func sectionView(_ section: DetailsPaneContent.Section) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(section.title)
                .font(font(11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 10, verticalSpacing: 6) {
                ForEach(section.rows) { row in
                    GridRow {
                        Text(row.label)
                            .font(font(12))
                            .foregroundStyle(.secondary)
                            .gridColumnAlignment(.trailing)
                            .accessibilityHidden(true)
                        value(row)
                            .font(font(12))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .contextMenu {
                        Button(loc("detailsPane.copy")) { copy(row.copyText) }
                    }
                    .accessibilityElement(children: .contain)
                    .accessibilityLabel(Text(row.label))
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private func value(_ row: DetailsPaneContent.Row) -> some View {
        switch row.value {
        case .text(let text):
            if row.isEditable, let key = row.key {
                EditableValue(text: text, placeholder: row.placeholder ?? "", onChange: { model.setText($0, for: key) }, onSubmit: { model.save() },
                              onCancel: { model.cancelEdits() })
                    .accessibilityLabel(Text(row.label))
            } else {
                // The value element carries its label (A11Y-G016: label-paired values).
                Text(text).textSelection(.enabled).accessibilityLabel(Text(row.label)).accessibilityValue(Text(text))
            }
        case .location(let text, let location):
            Button { model.navigate(to: location) } label: { Text(text).lineLimit(2).multilineTextAlignment(.leading) }
                .buttonStyle(.link)
                .accessibilityValue(Text(text))
        case .tags(let tags):
            if row.isEditable, let key = row.key {
                // One token per tag (A11Y-G016): VoiceOver reads each tag as its own element.
                DetailsTagTokenFieldView(tags: tags, placeholder: row.placeholder ?? "", label: row.label, textScale: textScale?.factor ?? 1,
                                         onChange: { names in model.setText(names.joined(separator: ", "), for: key) },
                                         onSubmit: { model.save() }, onCancel: { model.cancelEdits() })
            } else {
                HStack(spacing: 8) {
                    ForEach(tags, id: \.name) { tag in DetailsTagView(tag: tag) }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Text(row.label))
            }
        case .rating(let stars):
            DetailsRatingView(stars: stars, isEditable: row.isEditable) { value in
                if let key = row.key { model.setEdit(.rating(value), for: key) }
            }
        case .calculating:
            HStack(spacing: 6) {
                ProgressView().controlSize(.small)
                Text(loc("detailsPane.value.calculating")).foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .calculate:
            Button(loc("detailsPane.value.calculate")) {
                if let url = model.content.header.items.first?.url { model.requestSize(of: url) }
            }
            .buttonStyle(.link)
        case .multipleValues:
            if row.isEditable, let key = row.key {
                EditableValue(text: "", placeholder: loc("detailsPane.value.multiple"), onChange: { model.setText($0, for: key) }, onSubmit: { model.save() },
                              onCancel: { model.cancelEdits() })
                    .accessibilityLabel(Text(row.label))
            } else {
                Text(loc("detailsPane.value.multiple")).foregroundStyle(.secondary)
            }
        case .capacity(let capacity):
            CapacityBar(model: capacity)
        }
    }

    // MARK: Related (PANE-073)

    private func related(_ content: DetailsPaneContent) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(loc("detailsPane.section.related"))
                .font(font(11, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)
            ForEach(content.related) { related in
                Button(related.title) { model.select(related) }
                    .buttonStyle(.link)
                    .font(font(12))
            }
            if content.originalEmail != nil {
                Button(loc("detailsPane.related.originalEmail")) { model.openOriginalEmail() }
                    .buttonStyle(.link)
                    .font(font(12))
            }
        }
    }

    // MARK: Editing

    /// Save and Cancel. ↩ and ⎋ act inside the edited field (`onSubmit`, `onExitCommand`); the
    /// buttons carry no window-wide key equivalents, so ↩ in the item list still opens the item.
    private var editButtons: some View {
        HStack {
            Spacer()
            Button { model.cancelEdits() } label: { Text(loc("detailsPane.edit.cancel")).font(.system(size: buttonFontSize)).fixedSize() }
                .accessibilityIdentifier("detailsPane.edit.cancel")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.contentSpace)) } action: { [headerLayout] frame in
                    headerLayout?.editButtons["cancel"] = frame
                }
            Button { model.save() } label: { Text(loc("detailsPane.edit.save")).font(.system(size: buttonFontSize)).fixedSize() }
                .buttonStyle(.borderedProminent)
                .accessibilityIdentifier("detailsPane.edit.save")
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(Self.contentSpace)) } action: { [headerLayout] frame in
                    headerLayout?.editButtons["save"] = frame
                }
        }
        // Like the action buttons: scaled titles in a control size that fits them (A11Y-G081).
        .controlSize(buttonControlSize)
    }

    private func copy(_ text: String) {
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }
}

/// An editable value: shows the value or its placeholder, edits in place (PANE-075).
struct EditableValue: View {
    let text: String
    let placeholder: String
    let onChange: (String) -> Void
    let onSubmit: () -> Void
    let onCancel: () -> Void
    @State private var draft: String?

    var body: some View {
        TextField(placeholder, text: Binding(get: { draft ?? text }, set: { value in
            draft = value
            onChange(value)
        }))
        .textFieldStyle(.plain)
        .onSubmit {
            draft = nil
            onSubmit()
        }
        .onExitCommand {
            draft = nil
            onCancel()
        }
        .onChange(of: text) { _, _ in draft = nil }
    }
}
