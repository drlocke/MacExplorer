// Renders the DMG window background (660 × 420 pt) at 1× and 2× (MAC-G085): a soft gradient,
// an arrow from the app to the Applications folder and, above it, the install hint in English
// and German (a DMG window cannot be localized when it is mounted).
//   swift scripts/dmg-background.swift out.png out@2x.png
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("usage: dmg-background.swift <1x.png> <2x.png>\n".utf8))
    exit(1)
}

func render(scale: CGFloat, to path: String) throws {
    let size = CGSize(width: 660, height: 420)
    let pixels = CGSize(width: size.width * scale, height: size.height * scale)
    guard let context = CGContext(
        data: nil, width: Int(pixels.width), height: Int(pixels.height), bitsPerComponent: 8,
        bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { throw CocoaError(.fileWriteUnknown) }
    context.scaleBy(x: scale, y: scale)

    // Background gradient: a neutral white to cool grey (works for light and dark Finder
    // appearances).
    let colors = [
        CGColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1),
        CGColor(srgbRed: 0.91, green: 0.92, blue: 0.96, alpha: 1),
    ] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: [0, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: size.height), end: CGPoint(x: 0, y: 0), options: [])

    // Arrow between the icon positions (170, 210) and (490, 210) in Finder coordinates
    // (origin top-left), i.e. y = 420 - 210 in Core Graphics coordinates.
    let y = size.height - 210
    // Arrow in the ultramarine of the app icon's tile.
    context.setStrokeColor(CGColor(srgbRed: 0.188, green: 0.314, blue: 0.949, alpha: 0.85))
    context.setLineWidth(6)
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.move(to: CGPoint(x: 262, y: y))
    context.addLine(to: CGPoint(x: 392, y: y))
    context.strokePath()
    context.move(to: CGPoint(x: 372, y: y + 18))
    context.addLine(to: CGPoint(x: 396, y: y))
    context.addLine(to: CGPoint(x: 372, y: y - 18))
    context.strokePath()

    // Hint text above the icons (their tops are at y = 146 in Finder coordinates): English, then
    // German. German names the folder „Programme“, the name Finder shows for /Applications.
    let graphics = NSGraphicsContext(cgContext: context, flipped: false)
    NSGraphicsContext.current = graphics
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: 15, weight: .medium),
        .foregroundColor: NSColor(srgbRed: 0.25, green: 0.28, blue: 0.35, alpha: 1),
        .paragraphStyle: paragraph,
    ]
    let lines = [
        "Drag MacExplorer to Applications",
        "MacExplorer in den Ordner „Programme“ ziehen",
    ]
    let lineHeight: CGFloat = 24
    let firstLineTop: CGFloat = 70
    for (index, line) in lines.enumerated() {
        // Finder coordinates (origin top-left) to Core Graphics coordinates.
        let top = firstLineTop + CGFloat(index) * lineHeight
        line.draw(in: CGRect(x: 40, y: size.height - top - lineHeight, width: size.width - 80, height: lineHeight), withAttributes: attributes)
    }
    NSGraphicsContext.current = nil

    guard let image = context.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    let representation = NSBitmapImageRep(cgImage: image)
    representation.size = size
    guard let data = representation.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try data.write(to: URL(fileURLWithPath: path))
}

do {
    try render(scale: 1, to: arguments[1])
    try render(scale: 2, to: arguments[2])
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
