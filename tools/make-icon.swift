import AppKit
import CoreGraphics

// Draws branding version 2.5, "Comic frame": a yellow panel with a speech tail and an inked line inside its edge,
// holding a pen line that turns into sound bars, on near-black.
// Usage: swiftc -O tools/make-icon.swift -o make-icon, then
//   ./make-icon 1024 DrawStory/Assets.xcassets/AppIcon.appiconset/icon-1024.png
//   ./make-icon 180 DrawStory/Assets.xcassets/Mark.imageset/mark.png
let size = Int(CommandLine.arguments[1])!
let space = CGColorSpaceCreateDeviceRGB()
// No alpha channel: the App Store refuses an icon that has one.
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
// The shapes are written on a 100-unit grid with the origin at the top left.
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: CGFloat(size) / 100, y: -CGFloat(size) / 100)

func color(_ hex: UInt32) -> CGColor {
    CGColor(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}
let night = color(0x16181D), yellow = color(0xF2B705)

ctx.setFillColor(night)
ctx.fill(CGRect(x: 0, y: 0, width: 100, height: 100))

ctx.setFillColor(yellow)
ctx.addPath(CGPath(roundedRect: CGRect(x: 14, y: 17, width: 72, height: 47), cornerWidth: 6, cornerHeight: 6, transform: nil))
ctx.fillPath()
ctx.move(to: CGPoint(x: 30, y: 63))
ctx.addLine(to: CGPoint(x: 48, y: 63))
ctx.addLine(to: CGPoint(x: 25, y: 84))
ctx.closePath()
ctx.fillPath()

ctx.setStrokeColor(night)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.setLineWidth(2.2)
ctx.addPath(CGPath(roundedRect: CGRect(x: 19.5, y: 22.5, width: 61, height: 36), cornerWidth: 2.5, cornerHeight: 2.5, transform: nil))
ctx.strokePath()

ctx.setLineWidth(5)
ctx.move(to: CGPoint(x: 27, y: 40.5))
ctx.addCurve(to: CGPoint(x: 40, y: 40.5), control1: CGPoint(x: 31, y: 30.5), control2: CGPoint(x: 36, y: 30.5))
ctx.addCurve(to: CGPoint(x: 53, y: 40.5), control1: CGPoint(x: 44, y: 50.5), control2: CGPoint(x: 49, y: 50.5))
ctx.strokePath()
for (x, top, bottom) in [(60.0, 35.5, 45.5), (67.0, 30.5, 50.5), (74.0, 36.5, 44.5)] {
    ctx.move(to: CGPoint(x: x, y: top))
    ctx.addLine(to: CGPoint(x: x, y: bottom))
}
ctx.strokePath()

let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
