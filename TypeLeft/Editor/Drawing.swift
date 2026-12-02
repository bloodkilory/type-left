import AppKit

/// 位图绘制的小工具。画布一律左上角为原点、y 向下、单位是点。
nonisolated enum Draw {
    static func image(size: CGSize, scale: CGFloat, _ body: (CGContext) -> Void) -> CGImage? {
        let width = max(1, Int((size.width * scale).rounded(.up)))
        let height = max(1, Int((size.height * scale).rounded(.up)))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: scale, y: -scale)
        body(context)
        return context.makeImage()
    }

    /// 由预乘 alpha 的 RGBA 字节生成图像，第一行是图像顶部。
    static func bitmap(width: Int, height: Int, rgba: [UInt8]) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(rgba) as CFData) else { return nil }
        return CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        )
    }

    static func gray(_ white: CGFloat, _ alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: white, green: white, blue: white, alpha: alpha)
    }

    static func verticalGradient(_ context: CGContext, in rect: CGRect, stops: [(CGFloat, CGColor)]) {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let gradient = CGGradient(
                colorsSpace: space, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0)
              ) else { return }
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: rect.midX, y: rect.minY),
            end: CGPoint(x: rect.midX, y: rect.maxY),
            options: []
        )
    }
}

nonisolated struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

nonisolated struct ConeSpec: Equatable, Sendable {
    /// 光能照到的最远距离（点）。
    var reach: CGFloat
    /// 灯口以下保留的高度，只有一圈微弱的光晕。
    var below: CGFloat
    var spread: Double
    var level: Int
    /// 被灯照亮的纸色，以及灯光开到最强时的颜色。
    var lit: RGB
    var hot: RGB
}

nonisolated enum LightRenderer {
    /// 每点半个像素就够：光斑没有锐利细节，放大后反而更柔和。
    static let pixelsPerPoint: CGFloat = 0.5

    /// 台灯的光斑。图像宽 2×reach、高 reach+below，灯口在 (reach, reach)。
    /// 颜色是照亮的纸色，alpha 是亮度，盖在暗纸色上。
    static func cone(_ spec: ConeSpec) -> CGImage? {
        let ppp = Double(pixelsPerPoint)
        let reach = Double(spec.reach)
        let width = max(2, Int(2 * reach * ppp))
        let height = max(2, Int((reach + Double(spec.below)) * ppp))
        let half = spec.spread / 2 * .pi / 180
        let t = Double(spec.level) / 10
        let lit = spec.lit.mixed(with: spec.hot, t)
        let strength = 0.52 + 0.48 * t
        var rng = SplitMix64(state: 0x51A7)
        var data = [UInt8](repeating: 0, count: width * height * 4)

        for py in 0..<height {
            let y = reach - (Double(py) + 0.5) / ppp          // 向上为正
            for px in 0..<width {
                let x = (Double(px) + 0.5) / ppp - reach
                let distance = (x * x + y * y).squareRoot()
                let r = distance / reach
                var shape = 0.0
                if r < 1 {
                    let theta = atan2(abs(x), y)               // 0 是正上方
                    let edge = 1 - smoothstep(half - 0.13, half + 0.03, theta)
                    let radial = 1 - smoothstep(0.38, 1.0, r)
                    let limb = 0.82 + 0.18 * cos(min(theta / max(half, 0.01), 1) * .pi / 2)
                    shape = edge * pow(radial, 1.1) * limb
                }
                let glow = 0.45 * exp(-(distance * distance) / (2 * 24 * 24))
                var alpha = max(shape, glow) * strength
                alpha += (Double.random(in: 0..<1, using: &rng) - 0.5) / 255   // 抖动，免得暗部出色带
                alpha = min(max(alpha, 0), 1)
                let i = (py * width + px) * 4
                data[i] = UInt8(lit.r * alpha * 255)
                data[i + 1] = UInt8(lit.g * alpha * 255)
                data[i + 2] = UInt8(lit.b * alpha * 255)
                data[i + 3] = UInt8(alpha * 255)
            }
        }
        return bitmap(width: width, height: height, rgba: data)
    }

    /// 纸的颗粒：细噪点加零星的深色纤维点，可无缝平铺。
    static func grainTile(points: CGFloat, scale: CGFloat) -> CGImage? {
        let side = max(8, Int(points * scale))
        var rng = SplitMix64(state: 0xFA9E)
        var data = [UInt8](repeating: 0, count: side * side * 4)
        for i in 0..<(side * side) {
            let n = Double.random(in: -1...1, using: &rng)
            // 负值压暗、正值提亮，幅度都很小
            let alpha = n < 0 ? -n * 0.055 : n * 0.03
            let value = n < 0 ? 0.0 : 1.0
            data[i * 4] = UInt8(value * alpha * 255)
            data[i * 4 + 1] = UInt8(value * alpha * 255)
            data[i * 4 + 2] = UInt8(value * alpha * 255)
            data[i * 4 + 3] = UInt8(alpha * 255)
        }
        guard let noise = bitmap(width: side, height: side, rgba: data) else { return nil }
        return Draw.image(size: CGSize(width: points, height: points), scale: scale) { context in
            context.draw(noise, in: CGRect(x: 0, y: 0, width: points, height: points))
            for _ in 0..<26 {
                // 离边远一点，平铺时不会被切开
                let x = CGFloat.random(in: 4...(points - 4), using: &rng)
                let y = CGFloat.random(in: 4...(points - 4), using: &rng)
                let radius = CGFloat.random(in: 0.35...1.0, using: &rng)
                let alpha = CGFloat.random(in: 0.10...0.34, using: &rng)
                context.setFillColor(Draw.gray(0.05, alpha))
                context.fillEllipse(in: CGRect(x: x, y: y, width: radius * 2.4, height: radius * 1.6))
            }
        }
    }

    /// 纸面上方渐暗的一段：越往上离灯越远。第一行（顶部）最暗。
    static func topFade() -> CGImage? {
        let height = 96
        var data = [UInt8](repeating: 0, count: height * 4)
        for row in 0..<height {
            let t = 1 - Double(row) / Double(height - 1)
            data[row * 4 + 3] = UInt8(0.42 * t * t * 255)
        }
        return bitmap(width: 1, height: height, rgba: data)
    }

    private static func bitmap(width: Int, height: Int, rgba: [UInt8]) -> CGImage? {
        Draw.bitmap(width: width, height: height, rgba: rgba)
    }

    private static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = min(max((x - a) / (b - a), 0), 1)
        return t * t * (3 - 2 * t)
    }
}
