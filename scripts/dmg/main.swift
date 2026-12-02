// Draws the installer window's background. Usage: make-background <font.ttf> <output.tiff>
// Icon positions must match scripts/build-dmg.sh.
import AppKit

let width = 720, height = 520 // taller than the window, so any toolbar size is covered
let appX = 195, folderX = 525, iconY = 210
CTFontManagerRegisterFontsForURL(URL(fileURLWithPath: CommandLine.arguments[1]) as CFURL, .process, nil)

func draw(_ scale: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width * scale, pixelsHigh: height * scale, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = NSSize(width: width, height: height)
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let c = NSGraphicsContext.current!.cgContext
    func rect(_ hex: UInt32, _ x: Int, _ y: Int, _ w: Int, _ h: Int) {
        PixelArt.fill(c, hex, CGRect(x: x, y: height - y - h, width: w, height: h))
    }
    func text(_ string: String, _ size: CGFloat, _ hex: UInt32, y: Int) {
        let color = NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)
        let line = NSAttributedString(string: string, attributes: [.font: NSFont(name: "PressStart2P-Regular", size: size)!, .foregroundColor: color, .ligature: 0])
        line.draw(at: NSPoint(x: ((CGFloat(width) - line.size().width) / 2).rounded(), y: CGFloat(height - y) - size))
    }
    rect(0xFFF6E9, 0, 0, width, height)
    // Pink header with a dithered edge, like the app's title bar.
    rect(0xF7A9C0, 0, 0, width, 92)
    for x in stride(from: 0, to: width, by: 8) { rect(0xF7A9C0, x, 92, 4, 4); rect(0xF7A9C0, x + 4, 96, x % 16 == 0 ? 4 : 0, 4) }
    text("Install Awwthenticator", 16, 0x43264F, y: 28)
    text("Drag the cat to Applications", 12, 0x43264F, y: 58)
    // Arrow between the two icons.
    for (i, h) in [4, 4, 4, 4, 4, 4, 14, 12, 10, 8, 6, 4, 2].enumerated() { rect(0xDB5C8A, 308 + i * 8, iconY - h * 2, 8, h * 4) }
    for x in stride(from: 40, to: width - 40, by: 12) { rect(0xF7A9C0, x, 330, 4, 4) }
    text("First time opening it?", 12, 0x43264F, y: 350)
    text("macOS will block it. Click Done, then go to", 10, 0x7A5A80, y: 376)
    text("System Settings > Privacy & Security > Open Anyway", 10, 0x7A5A80, y: 396)
    return rep
}

// One file with normal and Retina versions.
let image = NSImage(size: NSSize(width: width, height: height))
[1, 2].forEach { image.addRepresentation(draw($0)) }
try image.tiffRepresentation(using: .lzw, factor: 0)!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
