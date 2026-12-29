import AppKit

let dir = URL(fileURLWithPath: CommandLine.arguments[1])
for size in [16, 32, 128, 256, 512] {
  for scale in [1, 2] {
    let n = size * scale
    let image = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8, samplesPerPixel: 4,
      hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(n) / 1024, y: CGFloat(n) / 1024)
    let base = NSBezierPath(
      roundedRect: NSRect(x: 92, y: 92, width: 840, height: 840), xRadius: 192, yRadius: 192)
    NSGradient(
      starting: NSColor(srgbRed: 0.06, green: 0.08, blue: 0.15, alpha: 1),
      ending: NSColor(srgbRed: 0.16, green: 0.23, blue: 0.31, alpha: 1))!.draw(in: base, angle: 73)
    ctx.setLineCap(.round)
    ctx.setLineWidth(92)
    ctx.setStrokeColor(NSColor(white: 1, alpha: 0.18).cgColor)
    ctx.strokeEllipse(in: CGRect(x: 262, y: 262, width: 500, height: 500))
    ctx.setStrokeColor(NSColor(srgbRed: 0.24, green: 0.92, blue: 0.84, alpha: 1).cgColor)
    ctx.addArc(
      center: CGPoint(x: 512, y: 512), radius: 250, startAngle: 0.5, endAngle: 5.35,
      clockwise: false)
    ctx.strokePath()
    ctx.setStrokeColor(NSColor.white.cgColor)
    ctx.move(to: CGPoint(x: 533, y: 491))
    ctx.addLine(to: CGPoint(x: 770, y: 254))
    ctx.strokePath()
    NSGraphicsContext.current = nil
    let name = "icon_\(size)x\(size)" + (scale == 2 ? "@2x" : "") + ".png"
    try image.representation(using: .png, properties: [:])!.write(
      to: dir.appendingPathComponent(name))
  }
}
