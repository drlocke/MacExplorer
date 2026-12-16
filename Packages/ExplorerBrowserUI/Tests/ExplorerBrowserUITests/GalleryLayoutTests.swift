import CoreGraphics
import Foundation
import Testing
@testable import ExplorerBrowserUI

/// PANE-057, PANE-060, PANE-061: the justified Gallery geometry.
@Suite(.timeLimit(.minutes(2)))
struct GalleryLayoutTests {
    private func metrics(rowHeight: CGFloat = 100) -> GalleryMetrics {
        var metrics = GalleryMetrics()
        metrics.rowHeight = rowHeight
        metrics.spacing = 4
        metrics.leadingMargin = 10
        metrics.trailingMargin = 10
        metrics.headerHeight = 30
        metrics.sectionSpacing = 12
        metrics.topMargin = 0
        metrics.bottomMargin = 10
        return metrics
    }

    private func spec(_ id: String, _ ratios: [CGFloat], header: Bool = true) -> GallerySectionSpec {
        GallerySectionSpec(id: id, hasHeader: header, aspectRatios: ratios)
    }

    @Test func fullRowsFillTheWidthExactlyAndKeepTheAspectRatios() {
        let ratios: [CGFloat] = [1.5, 0.75, 1, 1.333, 2, 0.8, 1.5, 1.2, 0.66, 1.77, 1, 1.5]
        let layout = GalleryLayout(sections: [spec("2026-09", ratios)], width: 820, metrics: metrics(), isRightToLeft: false)
        let available: CGFloat = 800
        let justified = layout.allRows.filter(\.isJustified)
        #expect(!justified.isEmpty)
        for row in justified {
            let frames = row.items.map { layout.frames[$0] }
            #expect(abs(frames.first!.minX - 10) < 0.01)
            #expect(abs(frames.last!.maxX - (10 + available)) < 0.01)
            for (index, frame) in frames.enumerated() {
                let expected = ratios[row.items.lowerBound + index]
                // Edges are rounded to points: the aspect ratio stays within 1 pt of width.
                #expect(abs(frame.width - expected * frame.height) <= 1.5)
                #expect(frame.height <= 100)
                if index > 0 { #expect(abs(frame.minX - frames[index - 1].maxX - 4) <= 1) }
            }
        }
    }

    @Test func theLastRowOfAMonthKeepsTheTargetHeight() {
        let layout = GalleryLayout(sections: [spec("a", [1, 1, 1, 1, 1, 1, 1, 1, 1])], width: 520, metrics: metrics(), isRightToLeft: false)
        let last = layout.allRows.last!
        #expect(!last.isJustified)
        #expect(last.height == 100)
        let frame = layout.frames[last.items.lowerBound]
        #expect(frame.minX == 10)
        #expect(frame.width == 100)
    }

    @Test func monthsStackWithHeadersAndSpacing() {
        let layout = GalleryLayout(sections: [spec("2026-09", [1, 1]), spec("2026-08", [1, 1, 1])], width: 820, metrics: metrics(), isRightToLeft: false)
        #expect(layout.sections.count == 2)
        #expect(layout.sections[0].headerFrame.minY == 0)
        #expect(layout.sections[0].headerFrame.height == 30)
        #expect(layout.frames[0].minY == 30)
        let second = layout.sections[1]
        #expect(second.headerFrame.minY == layout.sections[0].frame.maxY + 12)
        #expect(layout.frames[2].minY == second.headerFrame.maxY)
        #expect(second.items == 2..<5)
        #expect(layout.contentHeight == second.frame.maxY + 10)
    }

    @Test func theNameOrderHasNoHeader() {
        let layout = GalleryLayout(sections: [spec("all", [1, 1], header: false)], width: 820, metrics: metrics(), isRightToLeft: false)
        #expect(layout.sections[0].headerFrame.height == 0)
        #expect(layout.frames[0].minY == 0)
        #expect(layout.header(at: CGPoint(x: 20, y: 5)) == nil)
    }

    @Test func rightToLeftMirrorsTheRows() {
        let ltr = GalleryLayout(sections: [spec("a", [1, 2])], width: 820, metrics: metrics(), isRightToLeft: false)
        let rtl = GalleryLayout(sections: [spec("a", [1, 2])], width: 820, metrics: metrics(), isRightToLeft: true)
        #expect(rtl.frames[0].maxX == 820 - ltr.frames[0].minX)
        #expect(rtl.frames[0].minX > rtl.frames[1].minX)
        // ← and → follow the reading direction.
        #expect(rtl.item(from: 0, move: .left, pageHeight: 300) == 1)
        #expect(ltr.item(from: 0, move: .right, pageHeight: 300) == 1)
    }

    @Test func pointsHitTheirThumbnails() {
        let layout = GalleryLayout(sections: [spec("a", [1, 1, 1])], width: 820, metrics: metrics(), isRightToLeft: false)
        let frame = layout.frames[1]
        #expect(layout.item(at: CGPoint(x: frame.midX, y: frame.midY)) == 1)
        #expect(layout.item(at: CGPoint(x: frame.maxX + 2, y: frame.midY)) == nil)
        #expect(layout.header(at: CGPoint(x: 20, y: 10)) == 0)
        #expect(layout.items(intersecting: CGRect(x: 0, y: 0, width: frame.midX, height: 200)) == [0, 1])
    }

    @Test func arrowsMoveInTimelineOrderAndByRow() {
        // Width 530: four square tiles of ~100 pt per row.
        let ratios = Array(repeating: CGFloat(1), count: 10)
        let layout = GalleryLayout(sections: [spec("a", Array(ratios.prefix(6))), spec("b", Array(ratios.suffix(4)))], width: 530,
                                   metrics: metrics(), isRightToLeft: false)
        let perRow = layout.allRows[0].items.count
        #expect(perRow >= 4)
        #expect(layout.item(from: 0, move: .right, pageHeight: 300) == 1)
        #expect(layout.item(from: 0, move: .left, pageHeight: 300) == nil)
        #expect(layout.item(from: perRow - 1, move: .right, pageHeight: 300) == perRow)
        #expect(layout.item(from: 0, move: .down, pageHeight: 300) == perRow)
        // Down from the last row of a month reaches the next month.
        let lastOfFirst = 5
        #expect(layout.item(from: lastOfFirst, move: .down, pageHeight: 300).map { layout.sectionOfItem[$0] } == 1)
        #expect(layout.item(from: 3, move: .home, pageHeight: 300) == 0)
        #expect(layout.item(from: 3, move: .end, pageHeight: 300) == 9)
        #expect(layout.item(from: nil, move: .down, pageHeight: 300) == 0)
        #expect(layout.item(from: 0, move: .pageDown, pageHeight: 400).map { layout.rowOfItem[$0] }! > layout.rowOfItem[0])
    }

    @Test func theStickyHeaderStaysUntilTheNextMonthPushesIt() {
        let ratios = Array(repeating: CGFloat(1), count: 12)
        let layout = GalleryLayout(sections: [spec("a", ratios), spec("b", ratios)], width: 530, metrics: metrics(), isRightToLeft: false)
        #expect(layout.stickyHeaderFrame(forVisibleTop: 0) == nil)
        let sticky = layout.stickyHeaderFrame(forVisibleTop: 60)
        #expect(sticky?.section == 0)
        #expect(sticky?.frame.minY == 60)
        // Near the end of month "a" the header is pushed up by the next one.
        let end = layout.sections[0].frame.maxY
        let pushed = layout.stickyHeaderFrame(forVisibleTop: end - 10)
        #expect(pushed?.section == 0)
        #expect(pushed.map { $0.frame.maxY } == end)
        #expect(layout.stickyHeaderFrame(forVisibleTop: layout.sections[1].headerFrame.minY + 5)?.section == 1)
    }

    @Test func theScrubberMapsPositionsToMonths() {
        let ratios = Array(repeating: CGFloat(1), count: 8)
        let layout = GalleryLayout(sections: [spec("a", ratios), spec("b", ratios), spec("c", ratios)], width: 530, metrics: metrics(), isRightToLeft: false)
        #expect(layout.fraction(ofSection: 0) == 0)
        #expect(layout.fraction(ofSection: 1) > 0)
        #expect(layout.fraction(ofSection: 2) > layout.fraction(ofSection: 1))
        #expect(layout.section(atFraction: 0) == 0)
        #expect(layout.section(atFraction: layout.fraction(ofSection: 1)) == 1)
        #expect(layout.section(atFraction: 1) == 2)
        #expect(layout.section(atY: layout.sections[2].frame.minY + 1) == 2)
    }

    @Test func extremeAspectRatiosAreClamped() {
        let layout = GalleryLayout(sections: [spec("a", [40, 0.01, .nan])], width: 820, metrics: metrics(), isRightToLeft: false)
        #expect(layout.count == 3)
        for frame in layout.frames { #expect(frame.width >= 1 && frame.height >= 1) }
        #expect(layout.frames[0].width / layout.frames[0].height <= 4.1)
    }

    @Test func gridPositionsCountRowsAndColumns() {
        let layout = GalleryLayout(sections: [spec("a", Array(repeating: CGFloat(1), count: 6))], width: 530, metrics: metrics(), isRightToLeft: false)
        #expect(layout.gridPosition(of: 0)?.row == 0)
        #expect(layout.gridPosition(of: 0)?.column == 0)
        let perRow = layout.allRows[0].items.count
        #expect(layout.gridPosition(of: perRow)?.row == 1)
        #expect(layout.gridPosition(of: perRow)?.column == 0)
        #expect(layout.gridPosition(of: 1)?.column == 1)
    }
    /// PANE-066: laying out only the sections whose aspect ratios a loaded thumbnail corrected
    /// gives the geometry of a complete layout: the changed sections' rows, the later sections
    /// moved by the height difference, every item's frame, section and row, the content height.
    @Test(arguments: [false, true]) func relayingOutCorrectedSectionsMatchesACompleteLayout(rightToLeft: Bool) {
        var random = SplitMix(seed: rightToLeft ? 7 : 3)
        var specs = (0..<12).map { index in
            spec(String(format: "2026-%02d", index + 1), (0..<(5 + Int(random.next() % 60))).map { _ in [CGFloat(4.0 / 3.0), 0.75, 1.5, 1][Int(random.next() % 4)] },
                 header: index != 5)
        }
        var layout = GalleryLayout(sections: specs, width: 900, metrics: metrics(rowHeight: 120), isRightToLeft: rightToLeft)
        // Portrait thumbnails correct items of sections 2 and 7 (rows get taller or shorter).
        var changed: [Int: GallerySectionSpec] = [:]
        for section in [2, 7] {
            for item in stride(from: 0, to: specs[section].aspectRatios.count, by: 3) { specs[section].aspectRatios[item] = 0.75 }
            changed[section] = specs[section]
        }
        let relaidOut = layout.relayOut(changed)
        #expect(relaidOut)
        let complete = GalleryLayout(sections: specs, width: 900, metrics: metrics(rowHeight: 120), isRightToLeft: rightToLeft)
        #expect(layout.count == complete.count)
        #expect(layout.sectionOfItem == complete.sectionOfItem)
        #expect(layout.rowOfItem == complete.rowOfItem)
        #expect(layout.allRows.count == complete.allRows.count)
        #expect(abs(layout.contentHeight - complete.contentHeight) <= 1)
        for (index, (frame, expected)) in zip(layout.frames, complete.frames).enumerated() {
            #expect(abs(frame.minX - expected.minX) <= 0.5 && abs(frame.width - expected.width) <= 0.5, "item \(index)")
            #expect(abs(frame.minY - expected.minY) <= 1 && abs(frame.height - expected.height) <= 1, "item \(index)")
        }
        for (section, expected) in zip(layout.sections, complete.sections) {
            #expect(section.items == expected.items)
            #expect(abs(section.frame.minY - expected.frame.minY) < 0.01 && abs(section.headerFrame.minY - expected.headerFrame.minY) < 0.01)
        }
        // Queries see the moved geometry.
        let last = layout.count - 1
        #expect(layout.item(at: CGPoint(x: layout.frames[last].midX, y: layout.frames[last].midY)) == last)
        // A change of another shape (a different item count) is refused: the caller lays everything out.
        var other = specs[3]
        other.aspectRatios.append(1)
        let refused = !layout.relayOut([3: other])
        #expect(refused)
    }
}
