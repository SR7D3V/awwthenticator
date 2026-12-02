// Renders the app icon from PixelArt.swift. Usage: make-icon out.iconset
import AppKit

let out = CommandLine.arguments[1]
try FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let c = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
    c.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)

    // A 34 x 34 pixel scene inside the standard 824 pt icon tile.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824), p: CGFloat = 824 / 34
    c.addPath(CGPath(roundedRect: tile, cornerWidth: 186, cornerHeight: 186, transform: nil))
    c.clip()
    c.setShouldAntialias(false) // no seams between pixels
    func block(_ hex: UInt32, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
        guard w > 0, h > 0 else { return }
        PixelArt.fill(c, hex, CGRect(x: 100 + CGFloat(x) * p, y: 924 - CGFloat(y + h) * p, width: CGFloat(w) * p + 0.3, height: CGFloat(h) * p + 0.3))
    }
    // Sunset bands with a dithered edge between each.
    let sky: [UInt32] = [0x8D6BC9, 0xB07FD0, 0xD78FC6, 0xF5A3BD, 0xFFBFB8]
    for (i, hex) in sky.enumerated() {
        block(hex, 0, i * 6, 34, 6)
        if i > 0 { for x in stride(from: 0, to: 34, by: 2) { block(hex, x, i * 6 - 1, 1, 1); block(hex, x + 1, i * 6 - 2, (x / 2) % 2, 1) } }
    }
    for (x, y) in [(6, 5), (28, 4)] { block(0xFFF6E9, x, y - 1, 1, 3); block(0xFFF6E9, x - 1, y, 3, 1) }
    for (x, y) in [(9, 3), (25, 7), (31, 10), (3, 11)] { block(0xFFD977, x, y, 1, 1) }
    // Ground and the cat's shadow.
    block(0x6A4C9C, 0, 28, 34, 6); block(0x43264F, 0, 28, 34, 1); block(0x43264F, 6, 29, 22, 1)
    PixelArt.draw(PixelArt.cat(.awake), in: c, at: CGPoint(x: 100 + 3 * p, y: 100 + 5 * p), pixel: p, height: 1024)
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: URL(fileURLWithPath: "\(out)/icon_\(size)x\(size)@2x.png"))
}
