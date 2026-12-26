import AppKit

let dest = URL(fileURLWithPath: CommandLine.arguments[1])
func chunk(_ name: String, _ content: Data) -> Data {
    var length = UInt32(content.count + 8).bigEndian
    return Data(name.utf8) + Data(bytes: &length, count: 4) + content
}

var icons = Data()
for (n, tags) in [(16, ["icp4"]), (32, ["icp5", "ic11"]), (64, ["ic12"]),
              (128, ["ic07"]), (256, ["ic08", "ic13"]), (512, ["ic09", "ic14"]), (1024, ["ic10"])] {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    ctx.scaleBy(x: CGFloat(n)/1024, y: CGFloat(n)/1024)
    let box = CGPath(roundedRect: CGRect(x: 91, y: 91, width: 842, height: 842),
                     cornerWidth: 196, cornerHeight: 196, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 42, color: NSColor.black.withAlphaComponent(0.24).cgColor)
    ctx.setFillColor(NSColor.systemBlue.cgColor)
    ctx.addPath(box)
    ctx.fillPath()
    ctx.restoreGState()
    ctx.addPath(box)
    ctx.clip()
    let colors = [CGColor(red: 0.23, green: 0.68, blue: 1, alpha: 1),
                  CGColor(red: 0.10, green: 0.34, blue: 0.89, alpha: 1),
                  CGColor(red: 0.11, green: 0.16, blue: 0.55, alpha: 1)]
    let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil)!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 180, y: 925), end: CGPoint(x: 840, y: 90), options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(86)
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.move(to: CGPoint(x: 294, y: 706))
    ctx.addLine(to: CGPoint(x: 516, y: 515))
    ctx.addLine(to: CGPoint(x: 294, y: 324))
    ctx.strokePath()
    ctx.setStrokeColor(CGColor(red: 0.44, green: 1, blue: 0.84, alpha: 1))
    ctx.move(to: CGPoint(x: 535, y: 324))
    ctx.addLine(to: CGPoint(x: 750, y: 324))
    ctx.strokePath()
    let image = rep.representation(using: .png, properties: [:])!
    for tag in tags { icons.append(chunk(tag, image)) }
}
try chunk("icns", icons).write(to: dest)
