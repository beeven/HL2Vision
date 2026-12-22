// Composites the two visionOS app-icon layers into a 1024×1024 macOS icon
// PNG with a rounded-square clip. Run by scripts/make-icon.sh.
import AppKit

let args = CommandLine.arguments
guard args.count >= 4 else {
    fputs("usage: make-icon.swift back.png front.png out.png\n", stderr)
    exit(1)
}
let size = 1024
guard let back = NSImage(contentsOfFile: args[1]),
      let front = NSImage(contentsOfFile: args[2]),
      let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                 isPlanar: false, colorSpaceName: .deviceRGB,
                                 bytesPerRow: 0, bitsPerPixel: 0) else {
    fputs("could not load images\n", stderr)
    exit(1)
}

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
guard let ctx = NSGraphicsContext.current?.cgContext else { exit(1) }
let canvas = CGRect(x: 0, y: 0, width: size, height: size)
ctx.clear(canvas)

// macOS style: ~100 px margin, rounded-square body.
let inset: CGFloat = 100
let body = canvas.insetBy(dx: inset, dy: inset)
let radius: CGFloat = 185
ctx.addPath(CGPath(roundedRect: body, cornerWidth: radius, cornerHeight: radius, transform: nil))
ctx.clip()
back.draw(in: body, from: .zero, operation: .sourceOver, fraction: 1.0)
front.draw(in: body, from: .zero, operation: .sourceOver, fraction: 1.0)

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try png.write(to: URL(fileURLWithPath: args[3]))
