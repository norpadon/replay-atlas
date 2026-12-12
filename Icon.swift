// swift Icon.swift ReplayAtlas.icns
import AppKit

let output = URL(fileURLWithPath: CommandLine.arguments[1])
let folder = output.deletingPathExtension().appendingPathExtension("iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
func rgb(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat(hex >> $0 & 255) / 255 }
    return CGColor(colorSpace: colorSpace, components: channels + [alpha])!
}

func icon(_ size: Int) -> Data {
    let canvas = CGContext(
        data: nil, width: size, height: size, bitsPerComponent: 8,
        bytesPerRow: 0, space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(size) / 1024
    canvas.translateBy(x: 0, y: CGFloat(size))
    canvas.scaleBy(x: scale, y: -scale)
    let compact = size <= 64

    func surface(
        _ shape: CGPath, _ colors: [Int], start: CGPoint, end: CGPoint,
        rim: CGColor, width: CGFloat, shadow: CGFloat
    ) {
        canvas.saveGState()
        canvas.setShadow(
            offset: CGSize(width: 0, height: -shadow * scale),
            blur: shadow * scale * 1.6, color: rgb(0x020c14, 0.55))
        canvas.addPath(shape)
        canvas.setFillColor(rgb(colors[0]))
        canvas.fillPath()
        canvas.restoreGState()
        canvas.saveGState()
        canvas.addPath(shape)
        canvas.clip()
        let gradient = CGGradient(
            colorsSpace: colorSpace, colors: colors.map { rgb($0) } as CFArray,
            locations: nil)!
        canvas.drawLinearGradient(
            gradient, start: start, end: end,
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        canvas.addPath(shape)
        canvas.setLineWidth(width * 2)
        canvas.setStrokeColor(rim)
        canvas.strokePath()
        canvas.restoreGState()
    }

    let base = CGPath(
        roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824),
        cornerWidth: 186, cornerHeight: 186, transform: nil)
    surface(
        base, [0x35545a, 0x112734, 0x09131c],
        start: CGPoint(x: 380, y: 100), end: CGPoint(x: 620, y: 930),
        rim: rgb(0xd2f9ec, 0.17), width: 4, shadow: 14)

    // Contoured sheets with rounded corners, projected onto the map plane.
    let paper = CGPath(
        roundedRect: CGRect(x: -250, y: -250, width: 500, height: 500),
        cornerWidth: 46, cornerHeight: 46, transform: nil)
    for layer in (0...2).reversed() {
        let y = CGFloat(418 + 100 * layer)
        var projection = CGAffineTransform(a: 0.71, b: 0.43, c: -0.71, d: 0.43, tx: 512, ty: y)
        let sheet = paper.copy(using: &projection)!
        projection.ty += compact ? 34 : 21
        surface(
            paper.copy(using: &projection)!, [0x327d81, 0x206368, 0x0d404b, 0x123544],
            start: CGPoint(x: 175, y: y), end: CGPoint(x: 850, y: y),
            rim: rgb(0x052128, 0.3), width: 2, shadow: 25)
        let palette = [[0x85ebd5, 0x2caeaa, 0x146977], [0x37c9c3, 0x1f828a], [0x3fa7ad, 0x195769]]
        surface(
            sheet, palette[layer], start: CGPoint(x: 340, y: y - 175),
            end: CGPoint(x: 610, y: y + 170), rim: rgb(0xdbfff3, 0.53),
            width: compact ? 13 : 4, shadow: 0)
        if layer == 0 && !compact {
            canvas.saveGState()
            canvas.addPath(sheet)
            canvas.clip()
            canvas.concatenate(projection)
            canvas.setLineWidth(4.5)
            canvas.setStrokeColor(rgb(0xe2fff0, 0.38))
            for center in [CGPoint(x: -150, y: 210), CGPoint(x: 240, y: -115), CGPoint(x: -260, y: -310)] {
                for radius in stride(from: 35.0, through: 240, by: 35) {
                    for i in 0...240 {
                        let t = Double(i) * .pi / 120
                        let r = radius * (1 + 0.14 * sin(3 * t) + 0.09 * cos(5 * t + radius / 75))
                        let point = CGPoint(x: center.x + r * cos(t), y: center.y + r * sin(t))
                        if i == 0 { canvas.move(to: point) } else { canvas.addLine(to: point) }
                    }
                    canvas.strokePath()
                }
            }
            canvas.restoreGState()
        }
    }

    let play = CGMutablePath()
    let corners = [CGPoint(x: 412, y: 239), CGPoint(x: 718, y: 416), CGPoint(x: 412, y: 593)]
    play.move(to: CGPoint(x: 412, y: 416))
    for i in corners.indices {
        play.addArc(tangent1End: corners[i], tangent2End: corners[(i + 1) % 3], radius: 36)
    }
    play.closeSubpath()
    var depth = CGAffineTransform(translationX: 0, y: 21)
    surface(
        play.copy(using: &depth)!, [0xf4bf67, 0xb97520, 0xd59435],
        start: CGPoint(x: 412, y: 416), end: CGPoint(x: 680, y: 416),
        rim: rgb(0x411e05, 0.25), width: 2, shadow: 24)
    surface(
        play, [0xfff5bd, 0xffd674, 0xf7ae37],
        start: CGPoint(x: 420, y: 275), end: CGPoint(x: 565, y: 550),
        rim: rgb(0xffffe3, 0.73), width: 5, shadow: 0)
    return NSBitmapImageRep(cgImage: canvas.makeImage()!).representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for scale in 1...2 {
        let name = "icon_\(size)x\(size)" + (scale == 1 ? "" : "@2x") + ".png"
        try icon(size * scale).write(to: folder.appendingPathComponent(name))
    }
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", "-o", output.path, folder.path]
try tool.run()
tool.waitUntilExit()
exit(tool.terminationStatus)
