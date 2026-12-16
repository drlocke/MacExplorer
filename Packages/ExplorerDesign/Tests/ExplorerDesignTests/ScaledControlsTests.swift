import AppKit
import ExplorerCore
import Foundation
import Testing
@testable import ExplorerDesign

/// A11Y-G081, A11Y-G083: push buttons, the empty and problem states and the refusal balloon
/// follow the app text size from 85 to 225 % without cutting a title or running into each
/// other, and a live change restyles them in place.
@Suite(.limitedConcurrency, .timeLimit(.minutes(2)))
@MainActor
struct ScaledControlsTests {
    /// Every step of View ▸ Text Size.
    static let scales: [Double] = [0.85, 1, 1.25, 1.5, 1.75, 2, 2.25]

    @Test func aPushButtonTakesTheControlSizeThatHoldsItsScaledTitle() throws {
        let button = NSButton(title: "Erneut auf diesem Mac suchen", target: nil, action: nil)
        button.bezelStyle = .push
        for scale in Self.scales {
            let font = Typography(scale: scale).font(.body)
            ButtonTextFitting.fit(button, font: font, designSize: .regular)
            #expect(button.font?.pointSize == font.pointSize)
            #expect(button.intrinsicContentSize.height >= ButtonTextFitting.requiredHeight(for: font) - 0.5,
                    "at \(scale): \(button.intrinsicContentSize.height) pt for a \(ButtonTextFitting.requiredHeight(for: font))-pt line")
            #expect(!ButtonTextFitting.clipsTitle(button), "at \(scale)")
        }
        // 225 %: a larger control size or the flexible push bezel.
        #expect(button.controlSize != .regular || button.bezelStyle == .flexiblePush)
        // Back at 100 % the button has its design size and bezel again.
        ButtonTextFitting.fit(button, font: Typography().font(.body), designSize: .regular)
        #expect(button.controlSize == .regular)
        #expect(button.bezelStyle == .push)
    }

    @Test func aSmallButtonKeepsItsSizeAtTheDefaultTextSize() {
        let button = NSButton(title: "Don’t Show Again", target: nil, action: nil)
        button.bezelStyle = .push
        ButtonTextFitting.fit(button, font: Typography().font(.secondary), designSize: .small)
        #expect(button.controlSize == .small)
        #expect(button.bezelStyle == .push)
        ButtonTextFitting.fit(button, font: Typography(scale: 2.25).font(.secondary), designSize: .small)
        #expect(!ButtonTextFitting.clipsTitle(button))
        #expect(button.controlSize != .small)
    }

    @Test func aBorderlessLinkButtonOnlyTakesTheFont() {
        let link = NSButton(title: "Includes: 2 locations", target: nil, action: nil)
        link.isBordered = false
        let font = Typography(scale: 2.25).font(.secondary)
        ButtonTextFitting.fit(link, font: font, designSize: .small)
        #expect(link.font?.pointSize == font.pointSize)
        #expect(link.controlSize == .regular, "a link keeps its control size")
        #expect(!ButtonTextFitting.clipsTitle(link))
    }

    /// The German "no results" state at 225 % (the render of search-empty-de showed the four
    /// titles taller than their 24-pt bezels, running into each other).
    @Test func emptyStateButtonsHoldTheirTitlesAndDoNotOverlapAtTheLargestTextSize() throws {
        let titles = ["Erneut auf diesem Mac suchen", "Dateiinhalte durchsuchen", "Systemdateien einbeziehen", "Im Web suchen"]
        let view = EmptyStateView(content: .init(title: "Es wurden keine Suchergebnisse gefunden.", symbolName: "magnifyingglass",
                                                 actions: titles.map { title in .init(title: title) {} }))
        view.typography = Typography(scale: 2.25)
        view.frame = NSRect(x: 0, y: 0, width: 1_200, height: 700)
        view.layoutSubtreeIfNeeded()
        #expect(view.buttons.count == 4)
        let font = Typography(scale: 2.25).font(.body)
        for button in view.buttons {
            #expect(button.font?.pointSize == font.pointSize)
            #expect(button.frame.height >= ButtonTextFitting.requiredHeight(for: font) - 0.5, "\(button.title): \(button.frame)")
            #expect(button.frame.width >= button.intrinsicContentSize.width - 0.5, "\(button.title) is not squeezed")
        }
        for (index, button) in view.buttons.enumerated() {
            for other in view.buttons[(index + 1)...] {
                #expect(!button.frame.intersects(other.frame), "\(button.title) and \(other.title) overlap")
            }
        }
        // The text column grows with the text size, so the title wraps to fewer lines.
        #expect(view.titleLabel.preferredMaxLayoutWidth == (EmptyStateView.textWidth * 2.25).rounded())
        #expect(view.titleLabel.font?.pointSize == font.pointSize)
    }

    /// In an area narrower than the scaled text width the text wraps within the area, and the
    /// height the view asks for holds every line (a label told to wrap wider than it is shown
    /// asks for too few lines and is cut).
    @Test func theTextWrapsWithinANarrowAreaAndTheHeightHoldsEveryLine() throws {
        let view = EmptyStateView(content: .init(title: "Du hast keine Berechtigung, den Inhalt von „Locked“ zu sehen.",
                                                 message: "Bitte den Eigentümer dieses Ordners oder einen Administrator um Zugriff.",
                                                 actions: [.init(title: "Eigenschaften …") {}, .init(title: "Zurück") {}]))
        view.typography = Typography(scale: 2.25)
        let size = view.fittingSize(forWidth: 500)
        #expect(view.titleLabel.preferredMaxLayoutWidth == 500 - 2 * EmptyStateView.horizontalMargin)
        view.frame = NSRect(x: 0, y: 0, width: 500, height: size.height)
        view.layoutSubtreeIfNeeded()
        for label in [view.titleLabel, try #require(view.messageLabel)] {
            let font = try #require(label.font)
            let needed = NSAttributedString(string: label.stringValue, attributes: [.font: font])
                .boundingRect(with: NSSize(width: label.frame.width - 4, height: 10_000), options: [.usesLineFragmentOrigin, .usesFontLeading]).height
            #expect(label.frame.height >= ceil(needed) - 1, "\(label.stringValue) shows every line: \(label.frame)")
            let inView = label.convert(label.bounds, to: view)
            #expect(inView.minX >= -0.5 && inView.maxX <= 500.5, "\(label.stringValue) lies in the view: \(inView)")
        }
        // The wide case wraps at the scaled text width again.
        _ = view.fittingSize(forWidth: 2_000)
        #expect(view.titleLabel.preferredMaxLayoutWidth == (EmptyStateView.textWidth * 2.25).rounded())
    }

    /// A11Y-G081: a live text-size or contrast change restyles the state in place; the buttons
    /// (and the keyboard focus on one of them) stay.
    @Test func aLiveTextSizeChangeRestylesTheStateInPlaceAndKeepsTheFocus() throws {
        let view = EmptyStateView(content: .init(title: "You don’t have permission to view the contents of “Locked”.",
                                                 message: "Ask the owner of this folder or an administrator for access.", symbolName: "lock",
                                                 actions: [.init(title: "Properties") {}, .init(title: "Go Back") {}]))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        let buttons = view.buttons
        let first = try #require(buttons.first)
        #expect(window.makeFirstResponder(first))
        view.typography = Typography(scale: 2)
        #expect(view.buttons.map(ObjectIdentifier.init) == buttons.map(ObjectIdentifier.init), "the same buttons")
        #expect(window.firstResponder === first, "the focus stays on the button")
        #expect(first.font?.pointSize == Typography(scale: 2).pointSize(.body))
        #expect(!ButtonTextFitting.clipsTitle(first))
        #expect(view.titleLabel.font?.pointSize == Typography(scale: 2).pointSize(.body))
        #expect(view.messageLabel?.font?.pointSize == Typography(scale: 2).pointSize(.secondary))
        view.palette = Theme.Palette(increasesTextContrast: true)
        #expect(view.messageLabel?.textColor == Theme.secondaryTextHighContrast)
        #expect(window.firstResponder === first)
        view.typography = Typography()
        #expect(first.controlSize == EmptyStateView.buttonDesignSize)
        #expect(first.bezelStyle == .push)
        window.close()
    }
}
