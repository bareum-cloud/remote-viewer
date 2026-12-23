// 앱 아이콘을 그려 Packaging/AppIcon.icns 로 만든다.
//   swift scripts/make-icon.swift <빈 작업 폴더> Packaging/AppIcon.icns
import AppKit

let arguments = CommandLine.arguments
guard arguments.count == 3 else {
    FileHandle.standardError.write(Data("쓰는 법: swift scripts/make-icon.swift <빈 작업 폴더> <만들 icns>\n".utf8))
    exit(2)
}
let iconset = URL(fileURLWithPath: arguments[1]).appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

/// 1024 칸 위에 그린다: 청록 바탕, 뒤의 화면 하나와 앞의 화면 하나, 앞 화면 안의 화살표.
func draw() {
    let base = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186)
    NSGradient(starting: color(0x0F4C5C), ending: color(0x1B8A8F))!.draw(in: base, angle: 90)

    let back = NSBezierPath(roundedRect: NSRect(x: 372, y: 476, width: 400, height: 280), xRadius: 40, yRadius: 40)
    back.lineWidth = 34
    color(0x8FD3D1).setStroke()
    back.stroke()

    let front = NSBezierPath(roundedRect: NSRect(x: 236, y: 300, width: 440, height: 310), xRadius: 44, yRadius: 44)
    color(0xF7FBFA).setFill()
    front.fill()
    NSBezierPath(roundedRect: NSRect(x: 366, y: 236, width: 180, height: 34), xRadius: 17, yRadius: 17).fill()

    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 366, y: 455))
    arrow.line(to: NSPoint(x: 536, y: 455))
    arrow.move(to: NSPoint(x: 470, y: 525))
    arrow.line(to: NSPoint(x: 542, y: 455))
    arrow.line(to: NSPoint(x: 470, y: 385))
    arrow.lineWidth = 40
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    color(0xE36414).setStroke()
    arrow.stroke()
}

for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(pixels) / 1024)
        transform.concat()
        draw()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appendingPathComponent(name))
    }
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", arguments[2]]
try iconutil.run()
iconutil.waitUntilExit()
exit(iconutil.terminationStatus)
