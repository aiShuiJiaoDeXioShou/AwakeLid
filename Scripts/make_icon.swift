// 生成 1024×1024 应用图标 PNG：swift make_icon.swift out.png
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments[1]
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let rect = NSRect(x: 100, y: 100, width: 824, height: 824)
let shape = NSBezierPath(roundedRect: rect, xRadius: 185, yRadius: 185)
NSGradient(colors: [NSColor(srgbRed: 0.36, green: 0.33, blue: 0.95, alpha: 1),
                    NSColor(srgbRed: 0.13, green: 0.12, blue: 0.45, alpha: 1)])!
    .draw(in: shape, angle: -90)

func symbol(_ name: String, _ pt: CGFloat, _ color: NSColor, center: NSPoint) {
    let cfg = NSImage.SymbolConfiguration(pointSize: pt, weight: .medium)
        .applying(.init(paletteColors: [color]))
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(cfg) else { return }
    let s = img.size
    img.draw(in: NSRect(x: center.x - s.width / 2, y: center.y - s.height / 2, width: s.width, height: s.height))
}
symbol("laptopcomputer", 420, .white, center: NSPoint(x: 512, y: 470))
symbol("moon.zzz.fill", 170, NSColor(srgbRed: 1, green: 0.82, blue: 0.35, alpha: 1), center: NSPoint(x: 700, y: 720))

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
