// Draws the icon: a T whose bar tips under a weight. Usage: swift icon.swift folder.iconset
import AppKit

let out = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext, k = CGFloat(px) / 1024
    c.scaleBy(x: k, y: k)
    func rgb(_ h: Int, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat(h >> 16 & 255) / 255, green: CGFloat(h >> 8 & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a) }

    let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
    c.saveGState()
    c.setShadow(offset: CGSize(width: 0, height: -10 * k), blur: 24 * k, color: rgb(0, 0.3))
    c.addPath(tile); c.setFillColor(rgb(0xF7A9C4)); c.fillPath()
    c.restoreGState()
    c.addPath(tile); c.clip()

    c.setFillColor(rgb(0x2A0714))
    // The stem runs off the tile, so the mark stands on something.
    c.fill(CGRect(x: 512 - 74, y: 60, width: 148, height: 480))
    // The bar and its ball tip together around the top of the stem.
    c.translateBy(x: 512, y: 540)
    c.rotate(by: 0.24)
    c.addPath(CGPath(roundedRect: CGRect(x: -318, y: -74, width: 636, height: 148), cornerWidth: 74, cornerHeight: 74, transform: nil))
    c.fillPath()
    c.setFillColor(rgb(0xD92B1A))
    c.fillEllipse(in: CGRect(x: -318, y: 74, width: 226, height: 226))
    NSGraphicsContext.current!.flushGraphics()
    return rep.representation(using: .png, properties: [:])!
}

for s in [16, 32, 128, 256, 512] {
    try! draw(s).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s).png"))
    try! draw(s * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(s)x\(s)@2x.png"))
}
