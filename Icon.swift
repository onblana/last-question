import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let original = URL(fileURLWithPath: CommandLine.arguments[2])
guard let icon = NSBitmapImageRep(data: try Data(contentsOf: original))?.cgImage,
    icon.width == icon.height, icon.width >= 1024
else {
    throw CocoaError(.fileReadCorruptFile)
}

// macOS가 테두리를 다시 붙이지 않도록 검은 바탕을 캔버스 끝까지 채운다.
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let dim = n * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: dim, pixelsHigh: dim, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: rep)!.cgContext
        context.interpolationQuality = .high
        let bounds = CGRect(x: 0, y: 0, width: dim, height: dim)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(bounds)
        let bleed = CGFloat(dim) * 0.11
        context.draw(icon, in: bounds.insetBy(dx: -bleed, dy: -bleed))
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using: .png, properties: [:])!.write(
            to: output.appendingPathComponent("icon_\(n)x\(n)\(suffix).png"))
    }
}
