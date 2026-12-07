// Draws Kaskade's app icon. Run from the project folder:
//   swift scripts/make_icon.swift [A-E]    Resources/AppIcon.icns + pics/icon.png (default A)
//   swift scripts/make_icon.swift --sheet  pics/icon-proposals.png with every design
import AppKit

typealias Painter = (CGContext, CGFloat) -> Void
func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(red: r, green: g, blue: b, alpha: a) }

func tile(_ s: CGFloat, _ ctx: CGContext, _ top: CGColor, _ bottom: CGColor) -> CGPath {
    let rect = CGRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let path = CGPath(roundedRect: rect, cornerWidth: s * 0.18, cornerHeight: s * 0.18, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.01), blur: s * 0.025, color: rgb(0, 0, 0, 0.35))
    ctx.addPath(path); ctx.setFillColor(rgb(0, 0, 0)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState(); ctx.addPath(path); ctx.clip()
    let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [top, bottom] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(g, start: CGPoint(x: 0, y: s * 0.9), end: CGPoint(x: 0, y: s * 0.1), options: [])
    return path
}

// A: Kaskade — three download chevrons cascading down, fading in from the top.
let kaskade: Painter = { ctx, s in
    _ = tile(s, ctx, rgb(0.13, 0.36, 0.92), rgb(0.05, 0.74, 0.78))
    ctx.setLineCap(.round); ctx.setLineJoin(.round); ctx.setLineWidth(s * 0.075)
    for (i, y) in [0.66, 0.50, 0.34].enumerated() {
        ctx.setStrokeColor(rgb(1, 1, 1, [0.4, 0.7, 1.0][i]))
        ctx.move(to: CGPoint(x: s * 0.30, y: s * (y + 0.09)))
        ctx.addLine(to: CGPoint(x: s * 0.50, y: s * (y - 0.06)))
        ctx.addLine(to: CGPoint(x: s * 0.70, y: s * (y + 0.09)))
        ctx.strokePath()
    }
}

// E: Wasserfall — water pouring over a ledge in strands, landing in ripples.
let wasserfall: Painter = { ctx, s in
    _ = tile(s, ctx, rgb(0.06, 0.20, 0.45), rgb(0.05, 0.55, 0.70))
    ctx.setLineCap(.round)
    // ledge
    ctx.setFillColor(rgb(1, 1, 1))
    ctx.addPath(CGPath(roundedRect: CGRect(x: s * 0.22, y: s * 0.66, width: s * 0.56, height: s * 0.07),
                       cornerWidth: s * 0.035, cornerHeight: s * 0.035, transform: nil)); ctx.fillPath()
    // strands
    for (i, x) in [0.32, 0.41, 0.50, 0.59, 0.68].enumerated() {
        ctx.setStrokeColor(rgb(0.80, 0.96, 1, i % 2 == 0 ? 0.95 : 0.65)); ctx.setLineWidth(s * 0.035)
        ctx.move(to: CGPoint(x: s * x, y: s * 0.66))
        ctx.addCurve(to: CGPoint(x: s * (x + 0.02), y: s * 0.34),
                     control1: CGPoint(x: s * (x + 0.04), y: s * 0.56), control2: CGPoint(x: s * (x + 0.0), y: s * 0.44))
        ctx.strokePath()
    }
    // ripples
    ctx.setStrokeColor(rgb(1, 1, 1, 0.9)); ctx.setLineWidth(s * 0.03)
    ctx.strokeEllipse(in: CGRect(x: s * 0.30, y: s * 0.24, width: s * 0.42, height: s * 0.11))
    ctx.setStrokeColor(rgb(1, 1, 1, 0.45)); ctx.setLineWidth(s * 0.022)
    ctx.strokeEllipse(in: CGRect(x: s * 0.22, y: s * 0.20, width: s * 0.58, height: s * 0.17))
}

// B: Tropfen — a water drop with a download arrow cut out of it.
let tropfen: Painter = { ctx, s in
    _ = tile(s, ctx, rgb(0.33, 0.27, 0.92), rgb(0.12, 0.62, 0.95))
    let drop = CGMutablePath()
    drop.move(to: CGPoint(x: s * 0.5, y: s * 0.80))
    drop.addCurve(to: CGPoint(x: s * 0.5, y: s * 0.20), control1: CGPoint(x: s * 0.30, y: s * 0.55), control2: CGPoint(x: s * 0.18, y: s * 0.20))
    drop.addCurve(to: CGPoint(x: s * 0.5, y: s * 0.80), control1: CGPoint(x: s * 0.82, y: s * 0.20), control2: CGPoint(x: s * 0.70, y: s * 0.55))
    ctx.addPath(drop); ctx.setFillColor(rgb(1, 1, 1)); ctx.fillPath()
    ctx.setStrokeColor(rgb(0.22, 0.42, 0.93)); ctx.setLineWidth(s * 0.05); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: s * 0.5, y: s * 0.54)); ctx.addLine(to: CGPoint(x: s * 0.5, y: s * 0.30)); ctx.strokePath()
    ctx.move(to: CGPoint(x: s * 0.41, y: s * 0.39)); ctx.addLine(to: CGPoint(x: s * 0.5, y: s * 0.30)); ctx.addLine(to: CGPoint(x: s * 0.59, y: s * 0.39)); ctx.strokePath()
}

// C: Schwarm — the swarm: peers around a centre node that pulls pieces in.
let schwarm: Painter = { ctx, s in
    _ = tile(s, ctx, rgb(0.10, 0.12, 0.28), rgb(0.12, 0.30, 0.45))
    let c = CGPoint(x: s * 0.5, y: s * 0.5)
    let peers = (0..<6).map { i -> CGPoint in
        let a = CGFloat(i) / 6 * 2 * .pi + .pi / 2
        return CGPoint(x: c.x + cos(a) * s * 0.27, y: c.y + sin(a) * s * 0.27)
    }
    ctx.setLineWidth(s * 0.012); ctx.setStrokeColor(rgb(0.45, 0.85, 1, 0.45))
    for (i, p) in peers.enumerated() {
        ctx.move(to: p); ctx.addLine(to: peers[(i + 1) % 6]); ctx.strokePath()
        ctx.move(to: p); ctx.addLine(to: c); ctx.strokePath()
    }
    for (i, p) in peers.enumerated() {
        let r = s * (i % 2 == 0 ? 0.045 : 0.035)
        ctx.setFillColor(i % 2 == 0 ? rgb(0.35, 0.9, 0.75) : rgb(0.45, 0.75, 1))
        ctx.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
    }
    ctx.setFillColor(rgb(1, 1, 1)); let r = s * 0.11
    ctx.fillEllipse(in: CGRect(x: c.x - r, y: c.y - r, width: 2 * r, height: 2 * r))
    ctx.setStrokeColor(rgb(0.12, 0.28, 0.45)); ctx.setLineWidth(s * 0.03); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: c.x, y: c.y + s * 0.05)); ctx.addLine(to: CGPoint(x: c.x, y: c.y - s * 0.05)); ctx.strokePath()
    ctx.move(to: CGPoint(x: c.x - s * 0.04, y: c.y - s * 0.01)); ctx.addLine(to: CGPoint(x: c.x, y: c.y - s * 0.05)); ctx.addLine(to: CGPoint(x: c.x + s * 0.04, y: c.y - s * 0.01)); ctx.strokePath()
}

// D: K-Pfeil — a bold K whose lower leg becomes a download arrow.
let kpfeil: Painter = { ctx, s in
    _ = tile(s, ctx, rgb(1.0, 0.55, 0.20), rgb(0.93, 0.23, 0.45))
    ctx.setStrokeColor(rgb(1, 1, 1)); ctx.setLineWidth(s * 0.085); ctx.setLineCap(.round); ctx.setLineJoin(.round)
    ctx.move(to: CGPoint(x: s * 0.34, y: s * 0.74)); ctx.addLine(to: CGPoint(x: s * 0.34, y: s * 0.26)); ctx.strokePath()
    ctx.move(to: CGPoint(x: s * 0.66, y: s * 0.74)); ctx.addLine(to: CGPoint(x: s * 0.38, y: s * 0.50)); ctx.strokePath()
    ctx.move(to: CGPoint(x: s * 0.42, y: s * 0.52)); ctx.addLine(to: CGPoint(x: s * 0.64, y: s * 0.30)); ctx.strokePath()
    // arrowhead at the end of the lower leg
    ctx.setLineWidth(s * 0.07)
    ctx.move(to: CGPoint(x: s * 0.52, y: s * 0.27)); ctx.addLine(to: CGPoint(x: s * 0.67, y: s * 0.27)); ctx.addLine(to: CGPoint(x: s * 0.67, y: s * 0.42)); ctx.strokePath()
}

func png(_ paint: Painter, _ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    paint(NSGraphicsContext.current!.cgContext, CGFloat(px))
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

func write(_ rep: NSBitmapImageRep, _ url: URL) throws {
    try rep.representation(using: .png, properties: [:])!.write(to: url)
}

let designs: [(key: String, name: String, paint: Painter)] = [
    ("A", "Kaskade", kaskade), ("B", "Tropfen", tropfen), ("C", "Schwarm", schwarm),
    ("D", "K-Pfeil", kpfeil), ("E", "Wasserfall", wasserfall),
]

let args = CommandLine.arguments.dropFirst()
let root = URL(fileURLWithPath: ".")

if args.first == "--sheet" {
    // pics/icon-proposals.png: every design at Dock size and at 32 px.
    let W = designs.count * 300, H = 380
    let sheet = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: W, pixelsHigh: H, bitsPerSample: 8, samplesPerPixel: 4,
                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: sheet)
    NSColor(white: 0.95, alpha: 1).setFill(); NSRect(x: 0, y: 0, width: W, height: H).fill()
    for (i, d) in designs.enumerated() {
        let x = CGFloat(i * 300 + 22)
        NSImage(cgImage: png(d.paint, 512).cgImage!, size: .zero).draw(in: NSRect(x: x, y: 100, width: 256, height: 256))
        NSImage(cgImage: png(d.paint, 64).cgImage!, size: .zero).draw(in: NSRect(x: x + 112, y: 52, width: 32, height: 32))
        let label = "\(d.key) · \(d.name)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: NSColor.black]
        label.draw(at: NSPoint(x: x + 128 - label.size(withAttributes: attrs).width / 2, y: 14), withAttributes: attrs)
    }
    NSGraphicsContext.restoreGraphicsState()
    try FileManager.default.createDirectory(at: root.appendingPathComponent("pics"), withIntermediateDirectories: true)
    try write(sheet, root.appendingPathComponent("pics/icon-proposals.png"))
    print("Wrote pics/icon-proposals.png")
    exit(0)
}

// Resources/AppIcon.icns and pics/icon.png from one design (default A).
let key = args.first?.uppercased() ?? "A"
guard let design = designs.first(where: { $0.key == key }) else { print("unknown design \(key)"); exit(1) }
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try write(png(design.paint, base), iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try write(png(design.paint, base * 2), iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try p.run(); p.waitUntilExit()
try FileManager.default.createDirectory(at: root.appendingPathComponent("pics"), withIntermediateDirectories: true)
try write(png(design.paint, 512), root.appendingPathComponent("pics/icon.png"))
print(p.terminationStatus == 0 ? "Wrote Resources/AppIcon.icns and pics/icon.png (\(design.key) · \(design.name))" : "iconutil failed")
