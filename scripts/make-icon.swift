#!/usr/bin/env swift
// Renders the app icon into App/Resources/Assets.xcassets/AppIcon.appiconset and assets/icon.png.
// Drawn with plain CoreGraphics: SF Symbols may not be used in app icons.
//   swift scripts/make-icon.swift
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let iconset = root.appendingPathComponent("App/Resources/Assets.xcassets/AppIcon.appiconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255, blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

/// Draws on a 1024×1024 canvas (y up), following the macOS icon grid: an 824pt body with shadow.
func draw(_ ctx: CGContext) {
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: color(0x000000, 0.3))
    ctx.addPath(shape)
    ctx.setFillColor(color(0x7e22ce))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [color(0xa855f7), color(0x6d28d9)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 924), end: CGPoint(x: 512, y: 100), options: [])
    ctx.restoreGState()

    // Three checklist rows: the first one done.
    let rows: [(y: CGFloat, done: Bool, length: CGFloat)] = [(650, true, 330), (500, false, 380), (350, false, 270)]
    for row in rows {
        let circle = CGRect(x: 250, y: row.y - 48, width: 96, height: 96)
        if row.done {
            ctx.setFillColor(color(0xffffff))
            ctx.fillEllipse(in: circle)
            ctx.setStrokeColor(color(0x7e22ce))
            ctx.setLineWidth(18)
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.move(to: CGPoint(x: 274, y: row.y + 2))
            ctx.addLine(to: CGPoint(x: 293, y: row.y - 18))
            ctx.addLine(to: CGPoint(x: 324, y: row.y + 20))
            ctx.strokePath()
        } else {
            ctx.setStrokeColor(color(0xffffff, 0.9))
            ctx.setLineWidth(14)
            ctx.strokeEllipse(in: circle.insetBy(dx: 7, dy: 7))
        }
        ctx.setFillColor(color(0xffffff, row.done ? 0.55 : 0.9))
        let bar = CGRect(x: 396, y: row.y - 20, width: row.length, height: 40)
        ctx.addPath(CGPath(roundedRect: bar, cornerWidth: 20, cornerHeight: 20, transform: nil))
        ctx.fillPath()
    }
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
print("Wrote \(images.count) icon sizes to \(iconset.path)")
