import AppKit

let image = NSImage(size: NSSize(width: 1024, height: 1024))
image.lockFocus()

let frame = NSBezierPath(
    roundedRect: NSRect(x: 81, y: 81, width: 862, height: 862),
    xRadius: 194,
    yRadius: 194
)
NSColor(srgbRed: 0.074, green: 0.079, blue: 0.091, alpha: 1).setFill()
frame.fill()

let accent = NSColor(srgbRed: 1, green: 0.40, blue: 0.31, alpha: 1)
accent.setStroke()
let back = NSBezierPath()
back.move(to: NSPoint(x: 351, y: 680))
back.line(to: NSPoint(x: 351, y: 714))
back.curve(to: NSPoint(x: 387, y: 750), controlPoint1: NSPoint(x: 351, y: 736), controlPoint2: NSPoint(x: 365, y: 750))
back.line(to: NSPoint(x: 749, y: 750))
back.curve(to: NSPoint(x: 785, y: 714), controlPoint1: NSPoint(x: 771, y: 750), controlPoint2: NSPoint(x: 785, y: 736))
back.line(to: NSPoint(x: 785, y: 390))
back.curve(to: NSPoint(x: 749, y: 354), controlPoint1: NSPoint(x: 785, y: 368), controlPoint2: NSPoint(x: 771, y: 354))
back.line(to: NSPoint(x: 714, y: 354))
back.lineWidth = 23
back.lineCapStyle = .round
back.stroke()

accent.setFill()
NSBezierPath(
    roundedRect: NSRect(x: 231, y: 272, width: 424, height: 395),
    xRadius: 50,
    yRadius: 50
).fill()

NSColor(srgbRed: 0.17, green: 0.043, blue: 0.026, alpha: 1).setFill()
let play = NSBezierPath()
play.move(to: NSPoint(x: 405, y: 393))
play.line(to: NSPoint(x: 405, y: 546))
play.line(to: NSPoint(x: 529, y: 469))
play.close()
play.fill()
image.unlockFocus()

func png(at size: Int) -> Data {
    guard let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ), let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Could not allocate the icon bitmap.")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Could not encode the Cutprint icon.")
    }
    return data
}

func iconChunk(_ type: String, data: Data) -> Data {
    var result = Data(type.utf8)
    var length = UInt32(8 + data.count).bigEndian
    result.append(Data(bytes: &length, count: MemoryLayout<UInt32>.size))
    result.append(data)
    return result
}

var representations = Data()
for (type, size) in [("icp4", 16), ("icp5", 32), ("icp6", 64), ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024)] {
    representations.append(iconChunk(type, data: png(at: size)))
}
try iconChunk("icns", data: representations).write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
