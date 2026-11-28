import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

// Usage: swift cutout.swift in.jpg out.png
let args = CommandLine.arguments
guard args.count >= 3 else { fputs("usage: cutout in out\n", stderr); exit(2) }
let inPath = args[1]
let outPath = args[2]

guard let src = CGImageSourceCreateWithURL(URL(fileURLWithPath: inPath) as CFURL, nil),
      let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
    fputs("cannot read \(inPath)\n", stderr); exit(1)
}
let w = img.width, h = img.height
var buf = [UInt8](repeating: 0, count: w * h * 4)
let cs = CGColorSpaceCreateDeviceRGB()
guard let ctx = CGContext(data: &buf, width: w, height: h, bitsPerComponent: 8,
                          bytesPerRow: w * 4, space: cs,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fputs("no context\n", stderr); exit(1)
}
ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))

func corner(_ x: Int, _ y: Int) -> String {
    let i = (y * w + x) * 4
    return "\(buf[i]),\(buf[i+1]),\(buf[i+2])"
}
fputs("size \(w)x\(h) corners: \(corner(0,0)) | \(corner(w-1,0)) | \(corner(0,h-1)) | \(corner(w-1,h-1))\n", stderr)

// Background = near-white, low chroma. Flood fill from the frame edges so the
// white sticker outline and white highlights inside the figures survive.
func isBg(_ i: Int) -> Bool {
    let r = Int(buf[i]), g = Int(buf[i+1]), b = Int(buf[i+2])
    let mn = min(r, min(g, b)), mx = max(r, max(g, b))
    return mn >= 236 && (mx - mn) <= 16
}

var visited = [Bool](repeating: false, count: w * h)
var queue = [Int]()
queue.reserveCapacity(w * h / 2)
func seed(_ x: Int, _ y: Int) {
    let p = y * w + x
    if !visited[p] && isBg(p * 4) {
        visited[p] = true
        queue.append(p)
    }
}
for x in 0..<w { seed(x, 0); seed(x, h - 1) }
for y in 0..<h { seed(0, y); seed(w - 1, y) }

var head = 0
while head < queue.count {
    let p = queue[head]; head += 1
    let x = p % w, y = p / w
    if x > 0 { seed(x - 1, y) }
    if x < w - 1 { seed(x + 1, y) }
    if y > 0 { seed(x, y - 1) }
    if y < h - 1 { seed(x, y + 1) }
}
fputs("background px: \(queue.count) of \(w*h)\n", stderr)

var alpha = [Float](repeating: 1, count: w * h)
for p in queue { alpha[p] = 0 }

// Soften the hard flood edge: two small box blurs on the alpha channel.
func boxBlur(_ a: [Float], _ w: Int, _ h: Int) -> [Float] {
    var out = [Float](repeating: 0, count: a.count)
    for y in 0..<h {
        for x in 0..<w {
            var s: Float = 0, n: Float = 0
            for dy in -1...1 {
                let yy = y + dy
                if yy < 0 || yy >= h { continue }
                for dx in -1...1 {
                    let xx = x + dx
                    if xx < 0 || xx >= w { continue }
                    s += a[yy * w + xx]; n += 1
                }
            }
            out[y * w + x] = s / n
        }
    }
    return out
}
alpha = boxBlur(boxBlur(alpha, w, h), w, h)

// Premultiply with the refined alpha.
var out = [UInt8](repeating: 0, count: w * h * 4)
for p in 0..<(w * h) {
    let i = p * 4
    let a = alpha[p]
    out[i]     = UInt8(max(0, min(255, Float(buf[i])     * a)))
    out[i + 1] = UInt8(max(0, min(255, Float(buf[i + 1]) * a)))
    out[i + 2] = UInt8(max(0, min(255, Float(buf[i + 2]) * a)))
    out[i + 3] = UInt8(max(0, min(255, a * 255)))
}

// Tight crop around the figures with a small margin.
var minX = w, minY = h, maxX = -1, maxY = -1
for y in 0..<h {
    for x in 0..<w {
        if alpha[y * w + x] > 0.03 {
            if x < minX { minX = x }
            if x > maxX { maxX = x }
            if y < minY { minY = y }
            if y > maxY { maxY = y }
        }
    }
}
let pad = 2
minX = max(0, minX - pad); minY = max(0, minY - pad)
maxX = min(w - 1, maxX + pad); maxY = min(h - 1, maxY + pad)
let cw = maxX - minX + 1, ch = maxY - minY + 1
fputs("crop \(cw)x\(ch) at \(minX),\(minY)\n", stderr)

var cropped = [UInt8](repeating: 0, count: cw * ch * 4)
for y in 0..<ch {
    for x in 0..<cw {
        let s = ((y + minY) * w + (x + minX)) * 4
        let d = (y * cw + x) * 4
        cropped[d] = out[s]; cropped[d+1] = out[s+1]; cropped[d+2] = out[s+2]; cropped[d+3] = out[s+3]
    }
}

guard let outCtx = CGContext(data: &cropped, width: cw, height: ch, bitsPerComponent: 8,
                             bytesPerRow: cw * 4, space: cs,
                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
      let cg = outCtx.makeImage() else { fputs("no out image\n", stderr); exit(1) }

guard let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL,
                                                UTType.png.identifier as CFString, 1, nil) else {
    fputs("no dest\n", stderr); exit(1)
}
CGImageDestinationAddImage(dest, cg, nil)
CGImageDestinationFinalize(dest)
fputs("wrote \(outPath)\n", stderr)
