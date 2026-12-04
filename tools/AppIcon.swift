// Renders App/Assets.xcassets/AppIcon.appiconset/AppIcon.png.
// swiftc -O tools/AppIcon.swift -o /tmp/appicon && /tmp/appicon App/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import AppKit
import CoreGraphics

let size = 1024
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: cs,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// Flip to y-down.
ctx.translateBy(x: 0, y: CGFloat(size)); ctx.scaleBy(x: 1, y: -1)

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Background: deep ink blue, lighter toward the top-left.
let gradient = CGGradient(colorsSpace: cs, colors: [color(0x2B4BD6), color(0x14205A)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 1024, y: 1024), options: [])

// Subtle dot grid, like the default paper.
ctx.setFillColor(color(0xFFFFFF, 0.07))
for x in stride(from: 64, through: 960, by: 64) {
    for y in stride(from: 64, through: 960, by: 64) {
        ctx.fillEllipse(in: CGRect(x: x - 5, y: y - 5, width: 10, height: 10))
    }
}

// Ink stroke: a loop that ends at the nib's tip.
let tip = CGPoint(x: 560, y: 620)
let stroke = CGMutablePath()
stroke.move(to: CGPoint(x: 190, y: 780))
stroke.addCurve(to: CGPoint(x: 400, y: 580), control1: CGPoint(x: 260, y: 630), control2: CGPoint(x: 320, y: 540))
stroke.addCurve(to: CGPoint(x: 420, y: 800), control1: CGPoint(x: 490, y: 630), control2: CGPoint(x: 450, y: 850))
stroke.addCurve(to: tip, control1: CGPoint(x: 390, y: 750), control2: CGPoint(x: 470, y: 660))
ctx.addPath(stroke)
ctx.setStrokeColor(color(0xFFFFFF))
ctx.setLineWidth(34)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.strokePath()

// Fountain pen nib, tip at `tip`, pointing down-left (45°).
ctx.saveGState()
ctx.translateBy(x: tip.x, y: tip.y)
ctx.rotate(by: .pi / 4)   // body points up-right
ctx.scaleBy(x: 0.82, y: 0.82)
let nib = CGMutablePath()
// In this frame the tip is at (0,0) and the nib extends toward -y.
nib.move(to: CGPoint(x: 0, y: 0))
nib.addCurve(to: CGPoint(x: -118, y: -330), control1: CGPoint(x: -40, y: -70), control2: CGPoint(x: -118, y: -200))
nib.addLine(to: CGPoint(x: 118, y: -330))
nib.addCurve(to: CGPoint(x: 0, y: 0), control1: CGPoint(x: 118, y: -200), control2: CGPoint(x: 40, y: -70))
nib.closeSubpath()
ctx.addPath(nib)
ctx.setFillColor(color(0xFFFFFF))
ctx.fillPath()
// Collar and body.
ctx.setFillColor(color(0xF2C14E))
ctx.fill(CGRect(x: -126, y: -380, width: 252, height: 50))
ctx.setFillColor(color(0x0E1640))
let body = CGPath(roundedRect: CGRect(x: -126, y: -600, width: 252, height: 220), cornerWidth: 40, cornerHeight: 40, transform: nil)
ctx.addPath(body); ctx.fillPath()
ctx.setStrokeColor(color(0xFFFFFF, 0.9)); ctx.setLineWidth(10)
ctx.addPath(body); ctx.strokePath()
// Slit and breather hole, cut in the background's dark blue.
ctx.setStrokeColor(color(0x1B2D86))
ctx.setLineWidth(12)
ctx.move(to: CGPoint(x: 0, y: -20)); ctx.addLine(to: CGPoint(x: 0, y: -190)); ctx.strokePath()
ctx.setFillColor(color(0x1B2D86))
ctx.fillEllipse(in: CGRect(x: -26, y: -232, width: 52, height: 52))
ctx.restoreGState()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
