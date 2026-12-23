#!/usr/bin/env swift
//
// Draws the Conveyor app icon with Core Graphics and writes an .icns.
// No design tool, no binary assets in the repo: the icon is source code.
//
// Usage: swift scripts/make-icon.swift [output.icns]
//
import AppKit
import CoreGraphics
import Foundation
import ImageIO

let canvas: CGFloat = 1024
let squareInset: CGFloat = 100
let squareRadius: CGFloat = 185
let beltTop: CGFloat = 340
let beltHeight: CGFloat = 28

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: a)
}

func roundedPath(_ rect: CGRect, radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func gradient(_ ctx: CGContext, from: CGColor, to: CGColor, rect: CGRect, radius: CGFloat) {
    let path = roundedPath(rect, radius: radius)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    if let gradient = CGGradient(colorsSpace: space, colors: [to, from] as CFArray, locations: [0, 1]) {
        ctx.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: []
        )
    }
    ctx.restoreGState()
}

/// One floating window card resting on the belt.
func drawCard(_ ctx: CGContext, rect: CGRect, radius: CGFloat, body: CGColor, titleBar: CGColor) {
    let inset = rect.width * 0.1
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 34, color: color(0, 0, 0, 0.45))
    ctx.setFillColor(body)
    ctx.addPath(roundedPath(rect, radius: radius))
    ctx.fillPath()
    ctx.restoreGState()

    let bar = CGRect(x: rect.minX, y: rect.maxY - rect.height * 0.17, width: rect.width, height: rect.height * 0.17)
    ctx.saveGState()
    ctx.addPath(roundedPath(rect, radius: radius))
    ctx.clip()
    ctx.setFillColor(titleBar)
    ctx.fill(bar)

    // Traffic lights, the smallest readable hint that these are windows.
    let dot = max(2, rect.height * 0.032)
    for index in 0..<3 {
        let x = rect.minX + inset + CGFloat(index) * dot * 2.4
        let dotRect = CGRect(x: x, y: bar.midY - dot / 2, width: dot, height: dot)
        ctx.setFillColor(color(0, 0, 0, 0.22))
        ctx.fillEllipse(in: dotRect)
    }

    // Two content lines, proportional to the card so every size reads the same.
    ctx.setFillColor(color(0, 0, 0, 0.16))
    let lineHeight = max(2, rect.height * 0.035)
    let line1 = CGRect(x: rect.minX + inset, y: rect.maxY - rect.height * 0.36, width: rect.width * 0.66, height: lineHeight)
    let line2 = CGRect(x: rect.minX + inset, y: rect.maxY - rect.height * 0.46, width: rect.width * 0.44, height: lineHeight)
    for line in [line1, line2] {
        ctx.addPath(roundedPath(line, radius: lineHeight / 2))
    }
    ctx.fillPath()
    ctx.restoreGState()

    ctx.setStrokeColor(color(1, 1, 1, 0.10))
    ctx.setLineWidth(max(1, rect.width * 0.006))
    ctx.addPath(roundedPath(rect, radius: radius))
    ctx.strokePath()
}

func renderIcon(pixelSize: Int) -> CGImage? {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    ctx.interpolationQuality = .high
    ctx.setShouldAntialias(true)
    let scale = CGFloat(pixelSize) / canvas
    ctx.scaleBy(x: scale, y: scale)

    // Background plate.
    let plate = CGRect(
        x: squareInset,
        y: squareInset,
        width: canvas - squareInset * 2,
        height: canvas - squareInset * 2
    )
    gradient(ctx, from: color(0.13, 0.15, 0.20), to: color(0.03, 0.04, 0.06), rect: plate, radius: squareRadius)

    // Everything else is clipped to the plate, so the strip can run off the edge.
    ctx.saveGState()
    ctx.addPath(roundedPath(plate, radius: squareRadius))
    ctx.clip()

    // Glow under the belt.
    if let glow = CGGradient(
        colorsSpace: space,
        colors: [color(0.30, 0.85, 1.0, 0.38), color(0.30, 0.85, 1.0, 0)] as CFArray,
        locations: [0, 1]
    ) {
        ctx.drawRadialGradient(
            glow,
            startCenter: CGPoint(x: canvas / 2, y: beltTop + 10),
            startRadius: 10,
            endCenter: CGPoint(x: canvas / 2, y: beltTop + 10),
            endRadius: 420,
            options: []
        )
    }

    // The belt itself, running off both sides of the plate.
    let belt = CGRect(x: 60, y: beltTop, width: 904, height: beltHeight)
    gradient(ctx, from: color(0.82, 0.87, 0.94), to: color(0.40, 0.45, 0.54), rect: belt, radius: beltHeight / 2)
    ctx.setFillColor(color(0.32, 0.78, 0.95, 0.9))
    ctx.fill(CGRect(x: 60, y: beltTop, width: 904, height: 5))

    // Rollers.
    for index in 0..<6 {
        let x = 150 + CGFloat(index) * 132
        let roller = CGRect(x: x, y: beltTop - 22, width: 38, height: 38)
        gradient(ctx, from: color(0.58, 0.63, 0.71), to: color(0.18, 0.21, 0.26), rect: roller, radius: 19)
    }

    // Cards resting on the belt, biggest and brightest at the front.
    let base = beltTop + beltHeight - 6
    let cards: [(CGRect, CGFloat, CGColor, CGColor)] = [
        (CGRect(x: 170, y: base, width: 382, height: 380), 30, color(0.97, 0.98, 1.0), color(0.84, 0.88, 0.94)),
        (CGRect(x: 576, y: base, width: 268, height: 300), 24, color(0.85, 0.89, 0.96), color(0.71, 0.77, 0.87)),
        (CGRect(x: 866, y: base, width: 226, height: 240), 22, color(0.72, 0.78, 0.88), color(0.58, 0.65, 0.78)),
    ]
    for (rect, radius, body, bar) in cards {
        drawCard(ctx, rect: rect, radius: radius, body: body, titleBar: bar)
    }

    // A hint of light along the top edge of the plate.
    ctx.setStrokeColor(color(1, 1, 1, 0.12))
    ctx.setLineWidth(3)
    ctx.addPath(roundedPath(plate.insetBy(dx: 1.5, dy: 1.5), radius: squareRadius))
    ctx.strokePath()

    ctx.restoreGState()
    return ctx.makeImage()
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
        throw NSError(domain: "conveyor.icon", code: 1)
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw NSError(domain: "conveyor.icon", code: 2)
    }
}

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let iconset = root.appendingPathComponent("build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let variants: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

for variant in variants {
    guard let image = renderIcon(pixelSize: variant.pixels) else {
        FileHandle.standardError.write(Data("Could not render \(variant.name)\n".utf8))
        exit(1)
    }
    try writePNG(image, to: iconset.appendingPathComponent("\(variant.name).png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent(outputPath).path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else {
    FileHandle.standardError.write(Data("iconutil failed\n".utf8))
    exit(1)
}
print("✓ \(outputPath)")
