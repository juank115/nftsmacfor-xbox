import AppKit

// Fondo de 600×400 con flecha hacia Aplicaciones.
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 600, pixelsHigh: 400, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGradient(starting: NSColor(white: 0.90, alpha: 1), ending: NSColor(white: 0.98, alpha: 1))!
    .draw(in: NSRect(x: 0, y: 0, width: 600, height: 400), angle: 90)
let arrow = NSBezierPath()
arrow.move(to: NSPoint(x: 250, y: 210)); arrow.line(to: NSPoint(x: 345, y: 210))
arrow.move(to: NSPoint(x: 322, y: 232)); arrow.line(to: NSPoint(x: 348, y: 210)); arrow.line(to: NSPoint(x: 322, y: 188))
arrow.lineWidth = 9; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
NSColor(red: 0.15, green: 0.65, blue: 0.35, alpha: 1).setStroke(); arrow.stroke()
func text(_ s: String, y: CGFloat, size: CGFloat, bold: Bool) {
    let style = NSMutableParagraphStyle(); style.alignment = .center
    s.draw(in: NSRect(x: 0, y: y, width: 600, height: size * 1.5), withAttributes: [
        .font: bold ? NSFont.boldSystemFont(ofSize: size) : NSFont.systemFont(ofSize: size),
        .foregroundColor: NSColor(white: 0.2, alpha: 1), .paragraphStyle: style])
}
text("NfsT", y: 335, size: 28, bold: true)
text("Arrastra a Aplicaciones · Drag to Applications", y: 55, size: 14, bold: false)
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
