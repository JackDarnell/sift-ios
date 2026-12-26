// Draws the Sift app icon (light, dark and tinted variants) into the asset catalog.
// Usage: swift Scripts/icon.swift
import AppKit
import CoreGraphics

let size: CGFloat = 1024
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat((hex >> 16) & 0xFF) / 255, CGFloat((hex >> 8) & 0xFF) / 255,
                                            CGFloat(hex & 0xFF) / 255, alpha])!
}

struct Palette {
    var top: UInt32, bottom: UInt32          // background gradient
    var back: CGColor                        // card behind
    var front: CGColor                       // card in front
    var photoTop: UInt32, photoBottom: UInt32
    var sun: CGColor, hillFar: CGColor, hillNear: CGColor
}

let palettes: [(String, Palette)] = [
    ("AppIcon", Palette(top: 0x5AC8FA, bottom: 0x0A63F0, back: rgb(0xFFFFFF, 0.42), front: rgb(0xFFFFFF),
                        photoTop: 0x8FD6FF, photoBottom: 0x2F8BFF,
                        sun: rgb(0xFFFFFF), hillFar: rgb(0xFFFFFF, 0.55), hillNear: rgb(0xFFFFFF))),
    ("AppIcon-Dark", Palette(top: 0x2C2C2E, bottom: 0x0B0B0D, back: rgb(0x4DA3FF, 0.38), front: rgb(0x3B95FF),
                             photoTop: 0x1D1D1F, photoBottom: 0x101012,
                             sun: rgb(0x8FD0FF), hillFar: rgb(0x4DA3FF, 0.55), hillNear: rgb(0x6DB8FF))),
    ("AppIcon-Tinted", Palette(top: 0x000000, bottom: 0x000000, back: rgb(0xFFFFFF, 0.35), front: rgb(0xE6E6E6),
                               photoTop: 0x2A2A2A, photoBottom: 0x111111,
                               sun: rgb(0xFFFFFF), hillFar: rgb(0xFFFFFF, 0.5), hillNear: rgb(0xD0D0D0))),
]

func gradient(_ ctx: CGContext, _ top: UInt32, _ bottom: UInt32, from: CGFloat, to: CGFloat) {
    let g = CGGradient(colorsSpace: space, colors: [rgb(top), rgb(bottom)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

/// A portrait photo card centred on the origin.
let card = CGRect(x: -215, y: -275, width: 430, height: 550)

func draw(_ p: Palette) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    gradient(ctx, p.top, p.bottom, from: size, to: 0)

    // The card behind, leaning left.
    ctx.saveGState()
    ctx.translateBy(x: 432, y: 520)
    ctx.rotate(by: 13 * .pi / 180)
    ctx.addPath(CGPath(roundedRect: card, cornerWidth: 64, cornerHeight: 64, transform: nil))
    ctx.setFillColor(p.back)
    ctx.fillPath()
    ctx.restoreGState()

    // The card in front, mid-swipe to the right.
    ctx.saveGState()
    ctx.translateBy(x: 566, y: 500)
    ctx.rotate(by: -9 * .pi / 180)
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 50, color: rgb(0x000000, 0.28))
    ctx.addPath(CGPath(roundedRect: card, cornerWidth: 64, cornerHeight: 64, transform: nil))
    ctx.setFillColor(p.front)
    ctx.fillPath()
    ctx.setShadow(offset: .zero, blur: 0, color: nil)

    // The photo inside it: sky, sun and two hills.
    let photo = card.insetBy(dx: 36, dy: 36)
    ctx.addPath(CGPath(roundedRect: photo, cornerWidth: 34, cornerHeight: 34, transform: nil))
    ctx.clip()
    gradient(ctx, p.photoTop, p.photoBottom, from: photo.maxY, to: photo.minY)
    ctx.setFillColor(p.sun)
    ctx.fillEllipse(in: CGRect(x: photo.maxX - 150, y: photo.maxY - 160, width: 92, height: 92))

    func hill(_ points: [CGPoint], _ color: CGColor) {
        ctx.beginPath()
        ctx.move(to: CGPoint(x: photo.minX, y: photo.minY))
        ctx.addLine(to: points[0])
        ctx.addCurve(to: points[3], control1: points[1], control2: points[2])
        ctx.addLine(to: CGPoint(x: photo.maxX, y: photo.minY))
        ctx.closePath()
        ctx.setFillColor(color)
        ctx.fillPath()
    }
    hill([CGPoint(x: photo.minX, y: photo.minY + 150), CGPoint(x: photo.minX + 130, y: photo.minY + 330),
          CGPoint(x: photo.minX + 230, y: photo.minY + 210), CGPoint(x: photo.maxX, y: photo.minY + 120)], p.hillFar)
    hill([CGPoint(x: photo.minX, y: photo.minY + 60), CGPoint(x: photo.minX + 150, y: photo.minY + 90),
          CGPoint(x: photo.minX + 230, y: photo.minY + 250), CGPoint(x: photo.maxX, y: photo.minY + 190)], p.hillNear)
    ctx.restoreGState()
    return ctx.makeImage()!
}

let root = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().deletingLastPathComponent()
let folder = root.appendingPathComponent("Sift/Assets.xcassets/AppIcon.appiconset")
for (name, palette) in palettes {
    let data = NSBitmapImageRep(cgImage: draw(palette)).representation(using: .png, properties: [:])!
    try data.write(to: folder.appendingPathComponent("\(name).png"))
    print("Wrote \(name).png")
}
