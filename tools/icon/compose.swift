import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Usage: swift compose.swift back.png front.png out.png
// Stacks the icon layers exactly as the system does, for a visual check.
let a = CommandLine.arguments
guard a.count >= 4 else { exit(2) }
func load(_ p: String) -> CGImage? {
    guard let s = CGImageSourceCreateWithURL(URL(fileURLWithPath: p) as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(s, 0, nil)
}
guard let back = load(a[1]), let front = load(a[2]) else { fputs("read fail\n", stderr); exit(1) }
let w = back.width, h = back.height
let cs = CGColorSpaceCreateDeviceRGB()
var buf = [UInt8](repeating: 0, count: w * h * 4)
guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                          space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.interpolationQuality = .high
ctx.draw(back, in: CGRect(x: 0, y: 0, width: w, height: h))
ctx.draw(front, in: CGRect(x: 0, y: 0, width: w, height: h))
guard let img = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: a[3]) as CFURL,
                                                 UTType.png.identifier as CFString, 1, nil) else { exit(1) }
CGImageDestinationAddImage(dest, img, nil)
CGImageDestinationFinalize(dest)
