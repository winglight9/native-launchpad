#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate_icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputIcnsPath = CommandLine.arguments[1]
let fm = FileManager.default
let tempDir = fm.temporaryDirectory.appendingPathComponent("LaunchpadIcon-\(UUID().uuidString).iconset", isDirectory: true)
try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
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
    ) else { return nil }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let size = CGFloat(pixelSize)
    let inset = size * 0.098
    let baseRect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = baseRect.width * 0.225

    // Outer drop shadow
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowOffset = NSSize(width: 0, height: -size * 0.018)
    shadow.shadowBlurRadius = size * 0.036

    let basePath = NSBezierPath(roundedRect: baseRect, xRadius: cornerRadius, yRadius: cornerRadius)

    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSColor(calibratedWhite: 0.9, alpha: 1.0).setFill()
    basePath.fill()
    NSGraphicsContext.restoreGraphicsState()

    // Base metallic silver-slate gradient
    NSGraphicsContext.saveGraphicsState()
    basePath.addClip()
    let bgGradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.93, green: 0.94, blue: 0.96, alpha: 1.0),
        NSColor(calibratedRed: 0.78, green: 0.80, blue: 0.84, alpha: 1.0),
        NSColor(calibratedRed: 0.68, green: 0.71, blue: 0.76, alpha: 1.0)
    ])
    bgGradient?.draw(in: baseRect, angle: -90)
    NSGraphicsContext.restoreGraphicsState()

    // Subtle rim highlight
    NSColor.white.withAlphaComponent(0.55).setStroke()
    basePath.lineWidth = max(1.0, size * 0.006)
    basePath.stroke()

    // 3x3 colorful classic Launchpad tiles
    let tileColors: [[(NSColor, NSColor)]] = [
        // Top row (drawn in Cocoa coordinates where y=0 is bottom, so row 2 is top)
        [
            (NSColor(calibratedRed: 0.99, green: 0.42, blue: 0.36, alpha: 1), NSColor(calibratedRed: 0.88, green: 0.22, blue: 0.24, alpha: 1)),
            (NSColor(calibratedRed: 0.99, green: 0.78, blue: 0.22, alpha: 1), NSColor(calibratedRed: 0.95, green: 0.56, blue: 0.12, alpha: 1)),
            (NSColor(calibratedRed: 0.38, green: 0.86, blue: 0.48, alpha: 1), NSColor(calibratedRed: 0.18, green: 0.68, blue: 0.34, alpha: 1))
        ],
        [
            (NSColor(calibratedRed: 0.34, green: 0.76, blue: 0.99, alpha: 1), NSColor(calibratedRed: 0.14, green: 0.52, blue: 0.92, alpha: 1)),
            (NSColor(calibratedRed: 0.98, green: 0.98, blue: 0.99, alpha: 1), NSColor(calibratedRed: 0.86, green: 0.89, blue: 0.94, alpha: 1)),
            (NSColor(calibratedRed: 0.76, green: 0.44, blue: 0.98, alpha: 1), NSColor(calibratedRed: 0.54, green: 0.22, blue: 0.84, alpha: 1))
        ],
        [
            (NSColor(calibratedRed: 0.99, green: 0.36, blue: 0.62, alpha: 1), NSColor(calibratedRed: 0.84, green: 0.16, blue: 0.44, alpha: 1)),
            (NSColor(calibratedRed: 0.28, green: 0.84, blue: 0.82, alpha: 1), NSColor(calibratedRed: 0.12, green: 0.62, blue: 0.66, alpha: 1)),
            (NSColor(calibratedRed: 0.42, green: 0.48, blue: 0.98, alpha: 1), NSColor(calibratedRed: 0.24, green: 0.28, blue: 0.82, alpha: 1))
        ]
    ]

    let gridPadding = baseRect.width * 0.165
    let tileSpacing = baseRect.width * 0.075
    let tileSize = (baseRect.width - gridPadding * 2 - tileSpacing * 2) / 3.0
    let tileCorner = tileSize * 0.24

    for row in 0..<3 {
        for col in 0..<3 {
            let x = baseRect.minX + gridPadding + CGFloat(col) * (tileSize + tileSpacing)
            let y = baseRect.minY + gridPadding + CGFloat(2 - row) * (tileSize + tileSpacing)
            let tileRect = NSRect(x: x, y: y, width: tileSize, height: tileSize)
            let tilePath = NSBezierPath(roundedRect: tileRect, xRadius: tileCorner, yRadius: tileCorner)

            let tileShadow = NSShadow()
            tileShadow.shadowColor = NSColor.black.withAlphaComponent(0.24)
            tileShadow.shadowOffset = NSSize(width: 0, height: -size * 0.008)
            tileShadow.shadowBlurRadius = size * 0.015

            NSGraphicsContext.saveGraphicsState()
            tileShadow.set()
            NSColor.white.setFill()
            tilePath.fill()
            NSGraphicsContext.restoreGraphicsState()

            NSGraphicsContext.saveGraphicsState()
            tilePath.addClip()
            let pair = tileColors[row][col]
            let grad = NSGradient(starting: pair.0, ending: pair.1)
            grad?.draw(in: tileRect, angle: -90)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(name: String, px: Int)] = [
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

for item in sizes {
    guard let png = renderIcon(pixelSize: item.px) else {
        fputs("Failed to render \(item.name)\n", stderr)
        exit(1)
    }
    try png.write(to: tempDir.appendingPathComponent(item.name))
}

let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", tempDir.path, "-o", outputIcnsPath]
try process.run()
process.waitUntilExit()

try? fm.removeItem(at: tempDir)

if process.terminationStatus != 0 {
    fputs("iconutil failed with status \(process.terminationStatus)\n", stderr)
    exit(process.terminationStatus)
}
