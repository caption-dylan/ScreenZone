import Foundation
import CoreGraphics
import ImageIO

enum IconError: Error { case invalidInput, context, encode }

func render(input: URL, output: URL) throws {
    guard let source = CGImageSourceCreateWithURL(input as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
          image.width == 1024, image.height == 1024 else { throw IconError.invalidInput }
    let canvas = 1024
    guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
          let ctx = CGContext(data: nil, width: canvas, height: canvas, bitsPerComponent: 8,
                              bytesPerRow: canvas * 4, space: colorSpace,
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw IconError.context
    }
    ctx.clear(CGRect(x: 0, y: 0, width: canvas, height: canvas))
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)
    ctx.interpolationQuality = .high
    // Big Sur-style silhouette: transparent optical inset, NOT a white border.
    // The original image fills the entire rounded shape, without additional padding.
    let rect = CGRect(x: 100, y: 100, width: 824, height: 824)
    let path = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.addPath(path)
    ctx.clip()
    ctx.setFillColor(red: 0.14, green: 0.16, blue: 0.19, alpha: 1)
    ctx.fill(rect)
    ctx.draw(image, in: rect)
    guard let rendered = ctx.makeImage(),
          let destination = CGImageDestinationCreateWithURL(output as CFURL, "public.png" as CFString, 1, nil) else {
        throw IconError.encode
    }
    CGImageDestinationAddImage(destination, rendered, nil)
    guard CGImageDestinationFinalize(destination) else { throw IconError.encode }
}
guard CommandLine.arguments.count == 3 else {
    fputs("usage: render-legacy-icon.swift input.png output.png\n", stderr)
    exit(2)
}
do {
    try render(input: URL(fileURLWithPath: CommandLine.arguments[1]),
               output: URL(fileURLWithPath: CommandLine.arguments[2]))
} catch {
    fputs("ScreenZone icon rendering failed: \(error)\n", stderr)
    exit(1)
}
