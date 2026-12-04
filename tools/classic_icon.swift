// Draws the classic AppIcon.icns (S-023) when actool (Xcode) is missing:
// a red rounded square with a white sound wave, the sidebar's mark.
//   swift tools/classic_icon.swift Resources/AppIcon.icns
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/AppIcon.icns"
let set = FileManager.default.temporaryDirectory.appending(path: "AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    // macOS icon grid: 824/1024 body with shadow room
    let body = NSRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let path = NSBezierPath(roundedRect: body, xRadius: s * 0.18, yRadius: s * 0.18)
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
    shadow.shadowBlurRadius = s * 0.02
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    NSGraphicsContext.saveGraphicsState()
    shadow.set()
    NSGradient(colors: [NSColor(red: 0.98, green: 0.22, blue: 0.18, alpha: 1), NSColor(red: 0.80, green: 0.0, blue: 0.02, alpha: 1)])!
        .draw(in: path, angle: -90)
    NSGraphicsContext.restoreGraphicsState()
    // soft top light
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.22), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSBezierPath(roundedRect: body.insetBy(dx: s * 0.01, dy: s * 0.01), xRadius: s * 0.17, yRadius: s * 0.17), angle: -90)
    // sound wave: 9 bars, tallest in the middle
    let heights: [CGFloat] = [0.16, 0.30, 0.46, 0.34, 0.56, 0.34, 0.46, 0.30, 0.16]
    let barW = s * 0.046, gap = s * 0.030
    let totalW = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
    var x = s / 2 - totalW / 2
    NSColor.white.setFill()
    for h in heights {
        let bh = s * h
        NSBezierPath(roundedRect: NSRect(x: x, y: s / 2 - bh / 2, width: barW, height: bh), xRadius: barW / 2, yRadius: barW / 2).fill()
        x += barW + gap
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: set.appending(path: "icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: set.appending(path: "icon_\(size)x\(size)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", out]
try p.run()
p.waitUntilExit()
try? FileManager.default.removeItem(at: set)
print(p.terminationStatus == 0 ? "wrote \(out)" : "iconutil failed")
