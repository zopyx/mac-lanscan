#!/usr/bin/env swift
//
// make-icon.swift — draws the NetScope app icon and assembles NetScope.icns.
//
//   swift scripts/make-icon.swift [--out Artwork]
//
// Design: a dark glass squircle with a radar sweep, three range rings, a detected
// device in signal green and a small mesh of nodes. Everything is drawn with Core
// Graphics into explicit bitmap reps (never NSImage.lockFocus) so the output is
// deterministic and Retina slots are exact pixels.
//
// The icon is drawn at 1024 px and resampled with high interpolation for the
// smaller slots; 512 and 1024 are drawn natively.

import AppKit
import CoreGraphics
import CoreImage
import Foundation

// MARK: - Palette

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

let deepNavy = color(0x1B2A4A)
let navy = color(0x0C1424)
let ink = color(0x05080F)
let accent = color(0x4B9BFF)
let accentDeep = color(0x2E6BE0)
let signal = color(0x34D16E)

// MARK: - Geometry

/// Superellipse (n≈5) — the closest simple approximation of Apple's icon shape.
func squirclePath(in rect: CGRect, n: CGFloat = 5.0) -> CGPath {
    let path = CGMutablePath()
    let a = rect.width / 2, b = rect.height / 2
    let cx = rect.midX, cy = rect.midY
    let steps = 512
    for i in 0...steps {
        let t = CGFloat(i) / CGFloat(steps) * 2 * .pi
        let ct = cos(t), st = sin(t)
        let x = cx + a * copysign(pow(abs(ct), 2 / n), ct)
        let y = cy + b * copysign(pow(abs(st), 2 / n), st)
        if i == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
    }
    path.closeSubpath()
    return path
}

// MARK: - Drawing

/// Renders a radar beam into its own layer: a single wedge filled flat (no seams),
/// faded out radially with destination-in, then blurred. Composited as one image.
func beamLayer(size: CGFloat, center: CGPoint, startAngle: CGFloat, endAngle: CGFloat,
               radius: CGFloat, alpha: CGFloat, blur: CGFloat) -> CGImage? {
    let space = CGColorSpaceCreateDeviceRGB()
    guard let bctx = CGContext(data: nil, width: Int(size), height: Int(size),
                               bitsPerComponent: 8, bytesPerRow: 0, space: space,
                               bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    let wedge = CGMutablePath()
    wedge.move(to: center)
    wedge.addArc(center: center, radius: radius, startAngle: startAngle,
                 endAngle: endAngle, clockwise: false)
    wedge.closeSubpath()
    bctx.addPath(wedge)
    bctx.setFillColor(accent.copy(alpha: alpha) ?? accent)
    bctx.fillPath()

    // Fade out with distance from the centre, then fade the angular edges too:
    // two destination-in passes multiply, so the beam has no straight cut.
    let radial = CGGradient(colorsSpace: space,
                            colors: [CGColor(gray: 1, alpha: 1),
                                     CGColor(gray: 1, alpha: 0.70),
                                     CGColor(gray: 1, alpha: 0)] as CFArray,
                            locations: [0, 0.40, 1])!
    bctx.setBlendMode(.destinationIn)
    bctx.drawRadialGradient(radial, startCenter: center, startRadius: 0,
                            endCenter: center, endRadius: radius + 20, options: [])

    bctx.setBlendMode(.normal)

    guard let raw = bctx.makeImage() else { return nil }
    let input = CIImage(cgImage: raw)
    let blurred = input.clampedToExtent()
        .applyingGaussianBlur(sigma: size * blur)
        .cropped(to: input.extent)
    let context = CIContext(options: [.workingColorSpace: NSNull()])
    return context.createCGImage(blurred, from: input.extent)
}

func drawIcon(size: CGFloat) -> CGImage {
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size),
                              bitsPerComponent: 8, bytesPerRow: 0, space: space,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        fatalError("could not create bitmap context")
    }
    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high

    // Apple's grid: an 824 pt body inside a 1024 pt canvas.
    let body = CGRect(x: 100, y: 100, width: 824, height: 824)
    let shape = squirclePath(in: body)

    // 1. Baked drop shadow.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: 16), blur: 48, color: CGColor(gray: 0, alpha: 0.6))
    ctx.addPath(shape)
    ctx.setFillColor(ink)
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()

    // 2. Deep glass body: dark navy, brighter just above centre.
    let bodyGradient = CGGradient(colorsSpace: space,
                                  colors: [color(0x16233D), color(0x0A1020), color(0x04060B)] as CFArray,
                                  locations: [0, 0.5, 1])!
    ctx.drawLinearGradient(bodyGradient,
                           start: CGPoint(x: body.midX, y: body.maxY),
                           end: CGPoint(x: body.midX, y: body.minY),
                           options: [])

    let center = CGPoint(x: 512, y: 462)

    // 3. Soft blue bloom behind the radar centre.
    let bloom = CGGradient(colorsSpace: space,
                           colors: [accentDeep.copy(alpha: 0.38)!, accentDeep.copy(alpha: 0.0)!] as CFArray,
                           locations: [0, 1])!
    ctx.drawRadialGradient(bloom, startCenter: center, startRadius: 0,
                           endCenter: center, endRadius: 430, options: [])

    // 4. Range rings.
    for (index, radius) in [150.0, 245.0, 340.0].enumerated() {
        let alpha: CGFloat = [0.16, 0.12, 0.08][index]
        ctx.setStrokeColor(CGColor(gray: 1, alpha: alpha))
        ctx.setLineWidth(2.5)
        ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius,
                                     width: radius * 2, height: radius * 2))
    }

    // 5. Sweep: a wide soft halo plus a tight brighter core, both pointing at the
    //    detected device, so the icon reads as a radar rather than a glow.
    let beamStart = CGFloat.pi * 0.62
    let beamEnd = CGFloat.pi * 0.90
    if let halo = beamLayer(size: size, center: center,
                            startAngle: beamStart, endAngle: beamEnd,
                            radius: 360, alpha: 0.16, blur: 0.045) {
        ctx.draw(halo, in: body)
    }
    if let core = beamLayer(size: size, center: center,
                            startAngle: beamStart + 0.06, endAngle: beamEnd - 0.05,
                            radius: 330, alpha: 0.40, blur: 0.010) {
        ctx.draw(core, in: body)
    }

    // 6. Detected device on the middle ring, upper left.
    let deviceAngle = CGFloat.pi * 0.76
    let device = CGPoint(x: center.x + cos(deviceAngle) * 245,
                         y: center.y + sin(deviceAngle) * 245)
    let halo = CGGradient(colorsSpace: space,
                          colors: [signal.copy(alpha: 0.45)!, signal.copy(alpha: 0.0)!] as CFArray,
                          locations: [0, 1])!
    ctx.drawRadialGradient(halo, startCenter: device, startRadius: 0,
                           endCenter: device, endRadius: 150, options: [])
    ctx.setFillColor(signal)
    ctx.fillEllipse(in: CGRect(x: device.x - 25, y: device.y - 25, width: 50, height: 50))
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.80))
    ctx.setLineWidth(2.5)
    ctx.strokeEllipse(in: CGRect(x: device.x - 43, y: device.y - 43, width: 86, height: 86))

    // 7. Two quiet neighbours on the outer ring, lower right.
    let neighbours: [(angle: CGFloat, radius: CGFloat, dot: CGFloat)] = [
        (.pi * 0.16, 340, 12),
        (.pi * 0.32, 245, 9),
    ]
    for neighbour in neighbours {
        let point = CGPoint(x: center.x + cos(neighbour.angle) * neighbour.radius,
                            y: center.y + sin(neighbour.angle) * neighbour.radius)
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 14, color: CGColor(gray: 1, alpha: 0.30))
        ctx.setFillColor(CGColor(gray: 1, alpha: 0.90))
        ctx.fillEllipse(in: CGRect(x: point.x - neighbour.dot, y: point.y - neighbour.dot,
                                   width: neighbour.dot * 2, height: neighbour.dot * 2))
        ctx.restoreGState()
    }

    // 8. Centre emitter.
    ctx.setFillColor(CGColor(gray: 1, alpha: 0.92))
    ctx.fillEllipse(in: CGRect(x: center.x - 9, y: center.y - 9, width: 18, height: 18))
    ctx.setFillColor(accent)
    ctx.fillEllipse(in: CGRect(x: center.x - 5, y: center.y - 5, width: 10, height: 10))

    // 9. Glass reflections: a narrow specular at the top edge and a bounce at the bottom.
    let specular = CGGradient(colorsSpace: space,
                              colors: [CGColor(gray: 1, alpha: 0.10), CGColor(gray: 1, alpha: 0.0)] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(specular,
                           start: CGPoint(x: body.midX, y: body.maxY),
                           end: CGPoint(x: body.midX, y: body.maxY - 190),
                           options: [])

    let bounce = CGGradient(colorsSpace: space,
                            colors: [CGColor(gray: 1, alpha: 0.0), CGColor(gray: 1, alpha: 0.06)] as CFArray,
                            locations: [0, 1])!
    ctx.drawLinearGradient(bounce,
                           start: CGPoint(x: body.midX, y: body.minY + 110),
                           end: CGPoint(x: body.midX, y: body.minY),
                           options: [])

    // Corner vignette keeps the eye on the radar.
    let vignette = CGGradient(colorsSpace: space,
                              colors: [CGColor(gray: 0, alpha: 0.0), CGColor(gray: 0, alpha: 0.42)] as CFArray,
                              locations: [0.45, 1])!
    ctx.drawRadialGradient(vignette, startCenter: CGPoint(x: 512, y: 512), startRadius: 220,
                           endCenter: CGPoint(x: 512, y: 512), endRadius: 620, options: [])

    ctx.restoreGState()

    // 10. Rim light plus an inner dark line.
    ctx.saveGState()
    ctx.addPath(shape)
    ctx.clip()
    ctx.setLineWidth(3)
    ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.24))
    ctx.addPath(shape)
    ctx.strokePath()
    ctx.setStrokeColor(CGColor(gray: 0, alpha: 0.50))
    ctx.setLineWidth(3)
    ctx.addPath(squirclePath(in: body.insetBy(dx: 6, dy: 6)))
    ctx.strokePath()
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { fatalError("no image") }
    return image
}

// MARK: - Slots

func writePNG(_ image: CGImage, size: CGFloat, to url: URL) throws {
    var pixels = image
    if size < 512, image.width != Int(size) {
        guard let ctx = CGContext(data: nil, width: Int(size), height: Int(size),
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fatalError("context")
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        pixels = ctx.makeImage()!
    }
    let rep = NSBitmapImageRep(cgImage: pixels)
    rep.size = NSSize(width: size, height: size)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        fatalError("png encode failed for \(size)")
    }
    try data.write(to: url)
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let args = CommandLine.arguments
var artwork = root.appendingPathComponent("Artwork", isDirectory: true)
if let index = args.firstIndex(of: "--out"), index + 1 < args.count {
    artwork = URL(fileURLWithPath: args[index + 1], isDirectory: true)
}
let iconset = artwork.appendingPathComponent("NetScope.iconset", isDirectory: true)

try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

let master = drawIcon(size: 1024)
try writePNG(master, size: 1024, to: iconset.appendingPathComponent("icon_512x512@2x.png"))
try writePNG(drawIcon(size: 512), size: 512, to: iconset.appendingPathComponent("icon_512x512.png"))

let variants: [(String, CGFloat)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
]
for (name, size) in variants {
    try writePNG(master, size: size, to: iconset.appendingPathComponent(name))
}

let icns = artwork.appendingPathComponent("NetScope.icns")
let process = Process()
process.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
process.arguments = ["-c", "icns", iconset.path, "-o", icns.path]
try process.run()
process.waitUntilExit()
guard process.terminationStatus == 0 else {
    FileHandle.standardError.write(Data("iconutil failed\n".utf8))
    exit(1)
}

// Verify round-trip: every slot must survive.
let verify = artwork.appendingPathComponent(".verify.iconset", isDirectory: true)
try? FileManager.default.removeItem(at: verify)
let check = Process()
check.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
check.arguments = ["-c", "iconset", icns.path, "-o", verify.path]
try check.run()
check.waitUntilExit()
let slots = (try? FileManager.default.contentsOfDirectory(atPath: verify.path))?.filter { $0.hasSuffix(".png") } ?? []
// iconutil reuses one 256 px image for icon_128x128@2x and icon_256x256, so nine files
// are the complete set. Verify the actual pixel sizes rather than the file count.
var pixelSizes = Set<Int>()
for slot in slots {
    if let data = try? Data(contentsOf: verify.appendingPathComponent(slot)),
       let rep = NSBitmapImageRep(data: data) {
        pixelSizes.insert(rep.pixelsWide)
    }
}
try? FileManager.default.removeItem(at: verify)
let required = Set([16, 32, 64, 128, 256, 512, 1024])
guard required.isSubset(of: pixelSizes) else {
    let missing = required.subtracting(pixelSizes).sorted()
    FileHandle.standardError.write(Data("icns is missing sizes: \(missing)\n".utf8))
    exit(1)
}

// Preview next to the icon for review, plus the sizes that matter in a Dock or a list.
try writePNG(master, size: 1024, to: artwork.appendingPathComponent("NetScope-preview.png"))
for previewSize in [128.0, 64.0, 32.0] {
    let name = "NetScope-preview-\(Int(previewSize)).png"
    try writePNG(master, size: previewSize, to: artwork.appendingPathComponent(name))
}

let attributes = try? FileManager.default.attributesOfItem(atPath: icns.path)
let bytes = (attributes?[.size] as? Int) ?? 0
print("NetScope.icns written: \(slots.count) slots, \(bytes) bytes → \(icns.path)")
