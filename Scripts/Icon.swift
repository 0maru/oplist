import AppKit

let directory = URL(fileURLWithPath: CommandLine.arguments[1])

func paint(_ context: CGContext) {
    let base = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tile = CGPath(roundedRect: base, cornerWidth: 190, cornerHeight: 190, transform: nil)
    context.setShadow(offset: CGSize(width: 0, height: -14), blur: 26,
                      color: CGColor(gray: 0.07, alpha: 0.28))
    context.addPath(tile)
    context.fillPath()
    context.setShadow(offset: .zero, blur: 0, color: nil)
    context.addPath(tile)
    context.clip()
    let colors = [
        CGColor(srgbRed: 0.24, green: 0.66, blue: 1, alpha: 1),
        CGColor(srgbRed: 0.12, green: 0.36, blue: 0.91, alpha: 1),
        CGColor(srgbRed: 0.12, green: 0.15, blue: 0.61, alpha: 1)
    ]
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
                              colors: colors as CFArray, locations: [0, 0.55, 1])!
    context.drawLinearGradient(gradient, start: CGPoint(x: 250, y: 920),
                               end: CGPoint(x: 720, y: 92), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    context.addPath(tile)
    context.setStrokeColor(CGColor(gray: 1, alpha: 0.35))
    context.setLineWidth(10)
    context.strokePath()
    context.setLineCap(.round)
    context.setLineJoin(.round)
    context.setShadow(offset: CGSize(width: 0, height: -6), blur: 12, color: CGColor(gray: 0.08, alpha: 0.16))
    context.setLineWidth(58)
    context.setStrokeColor(CGColor(gray: 1, alpha: 1))
    context.move(to: CGPoint(x: 334, y: 414))
    context.addLine(to: CGPoint(x: 334, y: 610))
    context.move(to: CGPoint(x: 692, y: 486))
    context.addLine(to: CGPoint(x: 692, y: 573))
    context.addCurve(to: CGPoint(x: 580, y: 682), control1: CGPoint(x: 692, y: 647), control2: CGPoint(x: 652, y: 682))
    context.addLine(to: CGPoint(x: 514, y: 682))
    context.move(to: CGPoint(x: 578, y: 754))
    context.addLine(to: CGPoint(x: 506, y: 682))
    context.addLine(to: CGPoint(x: 578, y: 610))
    context.strokePath()
    for y in [CGFloat(332), CGFloat(692)] {
        context.strokeEllipse(in: CGRect(x: 266, y: y - 68, width: 136, height: 136))
    }
    context.setFillColor(CGColor(srgbRed: 0.21, green: 0.88, blue: 0.63, alpha: 1))
    context.fillEllipse(in: CGRect(x: 550, y: 194, width: 284, height: 284))
    context.setShadow(offset: .zero, blur: 0, color: nil)
    context.setLineWidth(41)
    context.setStrokeColor(CGColor(srgbRed: 0.02, green: 0.19, blue: 0.32, alpha: 1))
    context.move(to: CGPoint(x: 625, y: 337))
    context.addLine(to: CGPoint(x: 673, y: 289))
    context.addLine(to: CGPoint(x: 760, y: 381))
    context.strokePath()
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let ratio = CGFloat(pixels) / 1024
        context.scaleBy(x: ratio, y: ratio)
        paint(context)
        let bitmap = NSBitmapImageRep(cgImage: context.makeImage()!)
        let suffix = scale == 1 ? "" : "@2x"
        let file = directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
        try bitmap.representation(using: .png, properties: [:])!.write(to: file)
    }
}
