import AppKit
import Foundation

func renderIcon(pixelSize: Int) -> Data? {
    let size = CGFloat(pixelSize)
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    ) else {
        return nil
    }

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext

    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // macOS icon inset & continuous rounded rect
    let inset = size * 0.085
    let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = rect.width * 0.225
    let roundedPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    cg.saveGState()
    cg.addPath(roundedPath)
    cg.clip()

    // Warm crimson/coral macOS gradient
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let colors = [
        CGColor(colorSpace: colorSpace, components: [0.98, 0.36, 0.28, 1.0])!,
        CGColor(colorSpace: colorSpace, components: [0.82, 0.16, 0.18, 1.0])!
    ] as CFArray
    if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 1.0]) {
        cg.drawLinearGradient(
            gradient,
            start: CGPoint(x: size * 0.5, y: rect.maxY),
            end: CGPoint(x: size * 0.5, y: rect.minY),
            options: []
        )
    }
    cg.restoreGState()

    // Minimalist precision dial ring
    let center = CGPoint(x: size * 0.5, y: size * 0.48)
    let radius = rect.width * 0.30
    let strokeWidth = max(1.5, rect.width * 0.075)

    // Subtle track
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.28])!)
    cg.setLineWidth(strokeWidth)
    cg.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    cg.strokePath()

    // Active dial progress arc (clockwise from 12 o'clock)
    cg.setStrokeColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.96])!)
    cg.setLineCap(.round)
    cg.setLineWidth(strokeWidth)
    let startAngle = CGFloat.pi * 0.5
    let endAngle = startAngle - CGFloat.pi * 1.35
    cg.addArc(center: center, radius: radius, startAngle: startAngle, endAngle: endAngle, clockwise: true)
    cg.strokePath()

    // Top crown stem
    let crownWidth = rect.width * 0.15
    let crownHeight = max(1.5, rect.width * 0.055)
    let crownRect = CGRect(
        x: center.x - crownWidth * 0.5,
        y: center.y + radius + strokeWidth * 0.95,
        width: crownWidth,
        height: crownHeight
    )
    cg.setFillColor(CGColor(colorSpace: colorSpace, components: [1, 1, 1, 0.94])!)
    cg.addPath(CGPath(roundedRect: crownRect, cornerWidth: crownHeight * 0.5, cornerHeight: crownHeight * 0.5, transform: nil))
    cg.fillPath()

    // Center hand dot
    let dotRadius = max(1.2, rect.width * 0.048)
    cg.addEllipse(in: CGRect(x: center.x - dotRadius, y: center.y - dotRadius, width: dotRadius * 2, height: dotRadius * 2))
    cg.fillPath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

func generateIcon(outputPath: String) throws -> Int32 {
    let outputURL = URL(fileURLWithPath: outputPath)
    let tempDir = FileManager.default.temporaryDirectory
        .appendingPathComponent("PomoIcon-\(UUID().uuidString)", isDirectory: true)
    let iconsetURL = tempDir.appendingPathComponent("AppIcon.iconset", isDirectory: true)

    try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
    defer {
        try? FileManager.default.removeItem(at: tempDir)
    }

    let sizes: [(name: String, pixels: Int)] = [
        ("icon_16x16.png", 16),
        ("icon_16x16@2x.png", 32),
        ("icon_32x32.png", 32),
        ("icon_32x32@2x.png", 64),
        ("icon_128x128.png", 128),
        ("icon_128x128@2x.png", 256),
        ("icon_256x256.png", 256),
        ("icon_256x256@2x.png", 512),
        ("icon_512x512.png", 512),
        ("icon_512x512@2x.png", 1024)
    ]

    for entry in sizes {
        guard let data = renderIcon(pixelSize: entry.pixels) else {
            fputs("Failed to render \(entry.name)\n", stderr)
            return 1
        }
        try data.write(to: iconsetURL.appendingPathComponent(entry.name))
    }

    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    process.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
    try process.run()
    process.waitUntilExit()

    if process.terminationStatus != 0 {
        fputs("iconutil failed with status \(process.terminationStatus)\n", stderr)
    }
    return process.terminationStatus
}

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: swift generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

do {
    exit(try generateIcon(outputPath: CommandLine.arguments[1]))
} catch {
    fputs("Icon generation failed: \(error)\n", stderr)
    exit(1)
}
