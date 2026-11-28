import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Usage:
//   swift render_icon.swift back  <W> <H> <out.png>
//   swift render_icon.swift front <W> <H> <out.png> <couple.png>
// Layer 1 (back) is the night gradient, fully opaque. Layer 2 (front) is the
// couple with transparency, so tvOS can parallax them apart.
let a = CommandLine.arguments
guard a.count >= 5, let W = Int(a[2]), let H = Int(a[3]) else {
    fputs("usage: render_icon back|front W H out [couple]\n", stderr); exit(2)
}
let mode = a[1], outPath = a[4]
let cs = CGColorSpaceCreateDeviceRGB()

func save(_ buf: inout [UInt8], _ w: Int, _ h: Int) {
    guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8,
                              bytesPerRow: w * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
          let img = ctx.makeImage(),
          let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL,
                                                     UTType.png.identifier as CFString, 1, nil) else {
        fputs("cannot write \(outPath)\n", stderr); exit(1)
    }
    CGImageDestinationAddImage(dest, img, nil)
    CGImageDestinationFinalize(dest)
}

func rgb(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha)
}

let w = CGFloat(W), h = CGFloat(H)
let full = CGRect(x: 0, y: 0, width: w, height: h)

if mode == "back" {
    var buf = [UInt8](repeating: 0, count: W * H * 4)
    guard let ctx = CGContext(data: &buf, width: W, height: H, bitsPerComponent: 8,
                              bytesPerRow: W * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    // Vertical night gradient: #2B3468 -> #161A34 -> #08090F
    let base = CGGradient(colorsSpace: cs,
                          colors: [rgb(0x2B3468), rgb(0x161A34), rgb(0x08090F)] as CFArray,
                          locations: [0, 0.45, 1])!
    ctx.drawLinearGradient(base, start: CGPoint(x: 0, y: h), end: CGPoint(x: 0, y: 0), options: [])

    // Soft glow above the couple, same hue family as the highlight.
    let glow = CGGradient(colorsSpace: cs,
                          colors: [rgb(0x5C6FBE, 0.42), rgb(0x39447A, 0.16), rgb(0x2B3468, 0)] as CFArray,
                          locations: [0, 0.45, 1])!
    let center = CGPoint(x: w * 0.5, y: h * 0.70)
    ctx.drawRadialGradient(glow, startCenter: center, startRadius: 0,
                           endCenter: center, endRadius: h * 0.72, options: [])
    save(&buf, W, H)

} else if mode == "front" {
    guard a.count >= 6,
          let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: a[5]) as CFURL, nil),
          let couple = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
        fputs("cannot read couple image\n", stderr); exit(1)
    }
    var buf = [UInt8](repeating: 0, count: W * H * 4)
    guard let ctx = CGContext(data: &buf, width: W, height: H, bitsPerComponent: 8,
                              bytesPerRow: W * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    ctx.interpolationQuality = .high

    let targetH = h * 0.86
    let targetW = targetH * CGFloat(couple.width) / CGFloat(couple.height)
    let rect = CGRect(x: (w - targetW) / 2, y: h * 0.06, width: targetW, height: targetH)
    ctx.draw(couple, in: rect)
    save(&buf, W, H)

} else if mode == "mark" {
    // Нейтральный знак проекта: кинокадр с play. Никакой личной графики.
    var buf = [UInt8](repeating: 0, count: W * H * 4)
    guard let ctx = CGContext(data: &buf, width: W, height: H, bitsPerComponent: 8,
                              bytesPerRow: W * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
    ctx.interpolationQuality = .high
    let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)

    let frameH = h * 0.50
    let frameW = frameH * 1.5
    let frame = CGRect(x: (w - frameW) / 2, y: (h - frameH) / 2, width: frameW, height: frameH)
    let corner = h * 0.04
    ctx.addPath(CGPath(roundedRect: frame, cornerWidth: corner, cornerHeight: corner, transform: nil))
    ctx.setStrokeColor(white)
    ctx.setLineWidth(h * 0.042)
    ctx.strokePath()

    let playH = frameH * 0.42
    let cx = frame.midX + playH * 0.07
    ctx.move(to: CGPoint(x: cx - playH * 0.45, y: frame.midY - playH * 0.5))
    ctx.addLine(to: CGPoint(x: cx - playH * 0.45, y: frame.midY + playH * 0.5))
    ctx.addLine(to: CGPoint(x: cx + playH * 0.55, y: frame.midY))
    ctx.closePath()
    ctx.setFillColor(white)
    ctx.fillPath()
    save(&buf, W, H)

} else {
    fputs("unknown mode \(mode)\n", stderr); exit(2)
}
