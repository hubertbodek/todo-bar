#!/usr/bin/env swift
// Renders the app icon into App/Resources/Assets.xcassets/AppIcon.appiconset and assets/icon.png,
// and the menu bar template image into MenuBarIcon.imageset. Brand: docs/BRAND.md.
// Drawn with plain CoreGraphics: SF Symbols may not be used in app icons.
//   swift scripts/make-icon.swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let catalog = root.appendingPathComponent("App/Resources/Assets.xcassets")
let iconset = catalog.appendingPathComponent("AppIcon.appiconset")
let menuBarSet = catalog.appendingPathComponent("MenuBarIcon.imageset")
for dir in [iconset, menuBarSet] {
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
}

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

let ink: UInt32 = 0x16171B
let highlighter: UInt32 = 0xFFD60A

/// The mark: a check written like terminal output, followed by a block cursor.
/// Coordinates are on a 96-unit grid, y down, matching assets/mark.svg.
struct Mark {
    static let check = [CGPoint(x: 24, y: 50), CGPoint(x: 38, y: 64), CGPoint(x: 62, y: 34)]
    static let cursor = CGRect(x: 67, y: 46, width: 10, height: 19)
    static let cursorRadius: CGFloat = 1.5

    /// Draws into `rect` (y up), scaling the 96-unit grid to fit.
    static func draw(in ctx: CGContext, rect: CGRect, color fill: CGColor, lineWidth: CGFloat) {
        let scale = rect.width / 96
        func point(_ p: CGPoint) -> CGPoint { CGPoint(x: rect.minX + p.x * scale, y: rect.maxY - p.y * scale) }
        ctx.saveGState()
        ctx.setStrokeColor(fill)
        ctx.setFillColor(fill)
        ctx.setLineWidth(lineWidth * scale)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addLines(between: check.map(point))
        ctx.strokePath()
        let origin = point(CGPoint(x: cursor.minX, y: cursor.maxY))
        let box = CGRect(x: origin.x, y: origin.y, width: cursor.width * scale, height: cursor.height * scale)
        ctx.addPath(CGPath(roundedRect: box, cornerWidth: cursorRadius * scale, cornerHeight: cursorRadius * scale, transform: nil))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

/// Draws on a 1024×1024 canvas (y up), following the macOS icon grid: an 824pt body with shadow.
func draw(_ ctx: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.3))
    ctx.addPath(shape)
    ctx.setFillColor(color(ink))
    ctx.fillPath()
    ctx.restoreGState()

    // A faint top-down sheen so the body doesn't read as a flat hole in the Dock.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0x2A2C33), color(0x101114)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    // The 96-unit grid maps onto the body inset like the SVG: units 4…92 cover the body.
    let unit = body.width / 88
    let grid = CGRect(x: body.minX - 4 * unit, y: body.minY - 4 * unit, width: 96 * unit, height: 96 * unit)
    Mark.draw(in: ctx, rect: grid, color: color(highlighter), lineWidth: 9)
}

/// The menu bar glyph: the mark alone, black on clear, used as a template image so macOS tints it.
/// Wider strokes than the icon so it holds up at 18pt.
func menuBarPDF() -> Data {
    let data = NSMutableData()
    var box = CGRect(x: 0, y: 0, width: 18, height: 18)
    let ctx = CGContext(consumer: CGDataConsumer(data: data)!, mediaBox: &box, nil)!
    ctx.beginPDFPage(nil)
    // With an 8-unit stroke the mark spans grid x 20…76 and y 30…68 (centre 48, 49).
    // Scale it to 15pt wide and centre it in the 18pt box.
    let unit: CGFloat = 15 / 56
    let grid = CGRect(x: 9 - 48 * unit, y: 9 + 49 * unit - 96 * unit, width: 96 * unit, height: 96 * unit)
    Mark.draw(in: ctx, rect: grid, color: color(0x000000), lineWidth: 8)
    ctx.endPDFPage()
    ctx.closePDF()
    return data as Data
}

func png(size: Int) -> Data {
    let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high
    ctx.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    draw(ctx)
    let data = NSMutableData()
    let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    CGImageDestinationFinalize(dest)
    return data as Data
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try png(size: points * scale).write(to: iconset.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    .write(to: iconset.appendingPathComponent("Contents.json"))
try #"{ "info" : { "author" : "xcode", "version" : 1 } }"#.write(
    to: iconset.deletingLastPathComponent().appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
try png(size: 256).write(to: root.appendingPathComponent("assets/icon.png"))
try png(size: 1024).write(to: root.appendingPathComponent("assets/icon-1024.png"))

try menuBarPDF().write(to: menuBarSet.appendingPathComponent("MenuBarIcon.pdf"))
let menuBarContents: [String: Any] = [
    "images": [["idiom": "universal", "filename": "MenuBarIcon.pdf"]],
    "info": ["author": "xcode", "version": 1],
    "properties": ["preserves-vector-representation": true, "template-rendering-intent": "template"],
]
try JSONSerialization.data(withJSONObject: menuBarContents, options: [.prettyPrinted, .sortedKeys])
    .write(to: menuBarSet.appendingPathComponent("Contents.json"))
print("Wrote \(images.count) icon sizes to \(iconset.path) and the menu bar glyph to \(menuBarSet.path)")
