// Exports the icon of a built app bundle as the system renders it (Liquid Glass, default light
// appearance, with the macOS icon grid margin):
//   swift scripts/export-app-icon.swift build/Products.noindex/MacExplorer.app out.icns   (16–1024 pt, 1× and 2×)
//   swift scripts/export-app-icon.swift build/Products.noindex/MacExplorer.app out.png [pixels]   (default 1024)
//
// actool's AppIcon.icns fallback for an Icon Composer document only goes up to 256 px, so the DMG
// volume icon and the documentation image are exported from the compiled icon instead.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 || arguments.count == 4 else {
    FileHandle.standardError.write(Data("usage: export-app-icon.swift <App.app> <out.icns|out.png> [pixels]\n".utf8))
    exit(1)
}
let appPath = arguments[1]
let output = URL(fileURLWithPath: arguments[2])
guard FileManager.default.fileExists(atPath: appPath + "/Contents/Info.plist") else {
    FileHandle.standardError.write(Data("error: \(appPath) is not an app bundle\n".utf8))
    exit(1)
}
let icon = NSWorkspace.shared.icon(forFile: appPath)

func pngData(pixels: Int) throws -> Data {
    guard let representation = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: representation) else { throw CocoaError(.fileWriteUnknown) }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    icon.draw(in: NSRect(x: 0, y: 0, width: pixels, height: pixels), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let srgb = representation.converting(to: .sRGB, renderingIntent: .perceptual),
          let data = srgb.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
    return data
}

do {
    if output.pathExtension == "icns" {
        let iconset = FileManager.default.temporaryDirectory
            .appendingPathComponent("MacExplorerIcon-\(ProcessInfo.processInfo.processIdentifier).iconset")
        try? FileManager.default.removeItem(at: iconset)
        try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: iconset) }
        for points in [16, 32, 128, 256, 512] {
            try pngData(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
            try pngData(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
        }
        let iconutil = Process()
        iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
        iconutil.arguments = ["-c", "icns", iconset.path, "-o", output.path]
        try iconutil.run()
        iconutil.waitUntilExit()
        guard iconutil.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
    } else {
        let pixels = arguments.count == 4 ? Int(arguments[3]) ?? 1024 : 1024
        try pngData(pixels: pixels).write(to: output)
    }
} catch {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}
