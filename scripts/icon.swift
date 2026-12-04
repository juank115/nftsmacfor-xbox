import AppKit

// Icono: memoria USB blanca, estilo minimalista. Dibujado en un lienzo de 1024.
let out = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

func gray(_ w: CGFloat) -> NSColor { NSColor(white: w, alpha: 1) }
func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
func withShadow(_ alpha: CGFloat, _ blur: CGFloat, _ dy: CGFloat, scale: CGFloat, _ draw: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor(white: 0, alpha: alpha)
    // La sombra no sigue la transformación: hay que escalarla a mano.
    shadow.shadowBlurRadius = blur * scale
    shadow.shadowOffset = NSSize(width: 0, height: -dy * scale)
    shadow.set()
    draw()
    NSGraphicsContext.restoreGraphicsState()
}

func drawIcon(scale: CGFloat) {
    // Fondo gris claro con las proporciones de los iconos de macOS.
    let background = rounded(NSRect(x: 100, y: 100, width: 824, height: 824), 186)
    withShadow(0.28, 24, 12, scale: scale) { gray(0.86).setFill(); background.fill() }
    NSGradient(starting: gray(0.76), ending: gray(0.93))!.draw(in: background, angle: 90)

    // La memoria, inclinada.
    NSGraphicsContext.saveGraphicsState()
    let tilt = NSAffineTransform()
    tilt.translateX(by: 512, yBy: 512)
    tilt.rotate(byDegrees: -35)
    tilt.translateX(by: -512, yBy: -512)
    tilt.concat()

    // Conector metálico con sus dos ranuras.
    let plug = rounded(NSRect(x: 417, y: 610, width: 190, height: 185), 18)
    withShadow(0.25, 22, 12, scale: scale) { gray(0.75).setFill(); plug.fill() }
    NSGradient(colors: [gray(0.62), gray(0.93), gray(0.70)])!.draw(in: plug, angle: 0)
    gray(0.38).setFill()
    for x: CGFloat in [452, 530] { rounded(NSRect(x: x, y: 706, width: 42, height: 46), 7).fill() }

    // Cuerpo blanco.
    let body = rounded(NSRect(x: 372, y: 205, width: 280, height: 440), 78)
    withShadow(0.30, 38, 20, scale: scale) { NSColor.white.setFill(); body.fill() }
    NSGradient(colors: [gray(0.91), gray(1.0), gray(0.94)])!.draw(in: body, angle: 0)
    gray(0.84).setStroke(); body.lineWidth = 3; body.stroke()

    // Anilla para el llavero.
    let hole = rounded(NSRect(x: 477, y: 250, width: 70, height: 30), 15)
    NSGradient(starting: gray(0.86), ending: gray(0.74))!.draw(in: hole, angle: 90)
    NSGraphicsContext.restoreGraphicsState()
}

for (points, scale) in [16, 32, 128, 256, 512].flatMap({ [($0, 1), ($0, 2)] }) {
    let px = points * scale
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let factor = CGFloat(px) / 1024
    let transform = NSAffineTransform()
    transform.scale(by: factor)
    transform.concat()
    drawIcon(scale: factor)
    NSGraphicsContext.restoreGraphicsState()
    let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
    try rep.representation(using: .png, properties: [:])!.write(to: out.appendingPathComponent(name))
}
