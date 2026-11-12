// make_icon.swift — generate a macOS iconset (10 PNGs) for Aurora.
//
// A self-contained CoreGraphics builder: draws a dark rounded background, 12
// cyan equaliser bars with a filter-free glow (3 stacked passes), and 4
// dark-blue peak blocks above them. Writes PNGs via CGImageDestination to a
// standard iconutil directory (icon_16x16.png … icon_512x512@2x.png).
//
// Usage:  swift tools/make_icon.swift [iconset-dir]
//   defaults to Resources/AppIcon.iconset

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let barHeights: [Double] = [0.55, 0.80, 0.35, 1.00, 0.65, 0.90,
                            0.50, 0.75, 0.40, 0.85, 0.60, 0.45]

// The macOS 26 SDK does not import kCGImagePropertyICCProfileName.
// This is the constant's documented value; the CFDictionary cast bridges it.
let kICCProfileName = "ICC Profile Name"

func render(size: Int) -> CGImage? {
    let s = Double(size)
    // Pre-multiplied last (RGBA) is what PNG encoders expect.
    guard let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpace(name: CGColorSpace.genericRGBLinear),
          let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8,
                              bytesPerRow: size * 4, space: cs,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }

    let color = CGColor(red: 0.0, green: 0.898, blue: 1.0, alpha: 1.0)
    let peakColor = CGColor(red: 0.043, green: 0.231, blue: 0.549, alpha: 1.0)
    let bg = CGColor(red: 0.039, green: 0.055, blue: 0.086, alpha: 1.0)

    // Rounded-rect background (inset ~6%, radius ~22.5%).
    let bgInset: Double = 0.06
    let x = s * bgInset
    let y = s * bgInset
    let w = s * (1 - 2 * bgInset)
    let bgRect = CGRect(x: x, y: y, width: w, height: w)
    let bgRadius = bgRect.height * 0.225
    var path = CGPath(roundedRect: bgRect, cornerWidth: bgRadius,
                      cornerHeight: bgRadius, transform: nil)
    ctx.setFillColor(bg)
    ctx.addPath(path)
    ctx.fillPath()

    let slot = bgRect.width * 0.80 / Double(barHeights.count)
    let barW = slot * 0.62
    let baseY = bgRect.minY + bgRect.height * 0.82

    // 12 fake equaliser bars, each drawn with a 3-pass glow.
    for (i, h) in barHeights.enumerated() {
        let bx = bgRect.minX + Double(i) * slot + (slot - barW) / 2
        let hPx = h * bgRect.height * 0.44
        let bar = CGRect(x: bx, y: baseY - hPx, width: barW, height: hPx)
        path = CGPath(roundedRect: bar, cornerWidth: 2.0,
                      cornerHeight: 2.0, transform: nil)

        // Glow passes scale about the bar's own center.
        func aboutCenter(_ k: CGFloat) -> CGAffineTransform {
            let c = CGPoint(x: bar.midX, y: bar.midY)
            return CGAffineTransform(a: k, b: 0, c: 0, d: k,
                                     tx: c.x * (1 - k), ty: c.y * (1 - k))
        }

        // Pass 1: wide, transparent glow.
        ctx.saveGState()
        ctx.concatenate(aboutCenter(2.2))
        ctx.setFillColor(color.copy(alpha: 0.18) ?? color)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        // Pass 2: medium glow.
        ctx.saveGState()
        ctx.concatenate(aboutCenter(1.4))
        ctx.setFillColor(color.copy(alpha: 0.4) ?? color)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()

        // Pass 3: core bar.
        ctx.setFillColor(color)
        ctx.addPath(path)
        ctx.fillPath()

        // Peak block (above ~4 of the 12 bars, heights ~8% of size, gap ~5%).
        if [0, 4, 7, 11].contains(i) {
            let peakH = s * 0.08
            let peakGap = s * 0.05
            let block = CGRect(x: bar.minX, y: bar.maxY + peakGap - s * 0.01,
                               width: bar.width, height: peakH)
            path = CGPath(roundedRect: block, cornerWidth: 1.5,
                          cornerHeight: 1.5, transform: nil)
            ctx.setFillColor(peakColor)
            ctx.addPath(path)
            ctx.fillPath()
        }
    }

    return ctx.makeImage()
}

func main() -> Never {
    let args = Array(CommandLine.arguments)
    let dir = args.count > 1 ? URL(fileURLWithPath: args[1])
                             : URL(fileURLWithPath: "Resources").appendingPathComponent("AppIcon.iconset")
    try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

    let sizes = [16, 32, 64, 128, 256, 512, 1024]
    var created = [String]()
    for size in sizes {
        let names = (size < 512) ?
            ["icon_\(size)x\(size).png", "icon_\(size)x\(size)@2x.png"] :
            ["icon_\(size)x\(size).png"]
        for name in names {
            let url = dir.appendingPathComponent(name)
            guard let img = render(size: size),
                  let dest = CGImageDestinationCreateWithURL(
                      url as CFURL, UTType.png.identifier as CFString, size * size, nil)
            else {
                FileHandle.standardError.write("failed to write \(name)\n".data(using: .utf8)!)
                continue
            }
            CGImageDestinationAddImage(dest, img, [
                kICCProfileName: "sRGB IEC61966-2.1"
            ] as CFDictionary)
            CGImageDestinationFinalize(dest)
            created.append(name)
        }
    }

    print("Wrote \(created.count) icons to \(dir.path)")
    exit(created.isEmpty ? 1 : 0)
}

main()
