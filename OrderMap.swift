import SwiftUI

struct OrderMap: View {
    let match: Match
    let commands: [GameCommand]
    let time: Double
    let focused: GameCommand?

    // Each terrain byte is a palette index. Dim the game's colors to keep orders legible.
    private static let palette: CGColorSpace = {
        var colors: [UInt8] = []
        for id in 0...255 {
            let rgb = Names.shared.terrain[id] ?? 0x708581
            let r = rgb >> 16
            let g = rgb >> 8 & 255
            let b = rgb & 255
            let gray = (r + g + b) / 18
            colors += [UInt8(12 + gray + r / 3), UInt8(27 + gray + g / 3), UInt8(32 + gray + b / 3)]
        }
        return CGColorSpace(
            indexedBaseSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            last: 255, colorTable: colors)!
    }()

    var body: some View {
        Canvas { context, size in
            let side = match.header.dimension
            let n = Double(side)
            let width = min(size.width - 12, (size.height - 12) * 1.85)
            let height = width / 1.85
            // The game's origin is the south corner. X runs northeast, Y northwest.
            let dx = width / (2 * n)
            let dy = height / (2 * n)
            let iso = CGAffineTransform(
                a: dx, b: -dy, c: -dx, d: -dy,
                tx: size.width / 2, ty: (size.height + height) / 2)
            let bounds = CGRect(x: 0, y: 0, width: n, height: n)
            let diamond = Path(bounds).applying(iso)
            context.fill(diamond, with: .color(.sea.opacity(0.18)))
            if let tiles = match.terrain, let provider = CGDataProvider(data: Data(tiles) as CFData),
                let image = CGImage(
                    width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 8,
                    bytesPerRow: side, space: Self.palette, bitmapInfo: [],
                    provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
            {
                var map = context
                map.concatenate(iso)
                map.draw(Image(decorative: image, scale: 1).interpolation(.none), in: bounds)
            }
            context.stroke(diamond, with: .color(.white.opacity(0.28)), lineWidth: 1)

            func point(_ command: GameCommand) -> CGPoint? {
                guard let x = command.x, let y = command.y, bounds.contains(CGPoint(x: x, y: y)) else { return nil }
                return CGPoint(x: x, y: y).applying(iso)
            }
            let window = (time - 60)...time
            for order in commands where window.contains(order.time) {
                guard let p = point(order), let player = match.players[order.player] else { continue }
                let strength = 1 - (time - order.time) / 60
                let r = 1.4 + strength
                let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                context.stroke(dot, with: .color(.black.opacity(0.42)), lineWidth: 1.2)
                context.fill(dot, with: .color(player.tint.opacity(0.45 + 0.55 * strength)))
            }
            if let focused, window.contains(focused.time), let p = point(focused),
                let player = match.players[focused.player]
            {
                let target = CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)
                context.stroke(Path(ellipseIn: target), with: .color(.black.opacity(0.62)), lineWidth: 4)
                context.stroke(Path(ellipseIn: target), with: .color(.white), lineWidth: 1.5)
                context.fill(Path(ellipseIn: target.insetBy(dx: 3, dy: 3)), with: .color(player.tint))
            }
        }
    }
}
