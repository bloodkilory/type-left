import AppKit
import ImageIO

/// 灯头、导字板、滑轨和挂饰的绘制。
/// 灯头的材质优先用实物质感的贴图（`Resources/Heads/head_<材质>.png`，由 Google Flow 生成、
/// `Tools/prepare_head.swift` 处理），没有贴图的材质用代码画。其余都是代码画的矢量图形。
/// 每样东西都有白天和黑夜两个版本：黑夜里只有灯口附近有光，其余都压暗。
nonisolated enum HeadArt {
    // MARK: 灯头

    private struct Look {
        var top: RGB
        var mid: RGB
        var bottom: RGB
        /// 釉面、漆面顶部那道高光的强度。
        var gloss: CGFloat
        /// 黑夜里盖上去的暗色的不透明度。
        var nightDim: CGFloat
    }

    private static func look(_ material: HeadMaterial) -> Look {
        switch material {
        case .ink:
            Look(top: RGB(77, 77, 73), mid: RGB(62, 62, 59), bottom: RGB(48, 48, 46), gloss: 0, nightDim: 0)
        case .celadon:
            Look(top: RGB(184, 214, 202), mid: RGB(152, 190, 178), bottom: RGB(106, 146, 136), gloss: 0.55, nightDim: 0.46)
        case .lacquer:
            Look(top: RGB(206, 60, 44), mid: RGB(172, 36, 30), bottom: RGB(116, 20, 18), gloss: 0.36, nightDim: 0.44)
        case .porcelain:
            Look(top: RGB(250, 250, 247), mid: RGB(236, 238, 237), bottom: RGB(194, 201, 207), gloss: 0.6, nightDim: 0.5)
        case .walnut:
            Look(top: RGB(128, 86, 56), mid: RGB(100, 64, 41), bottom: RGB(62, 38, 24), gloss: 0.2, nightDim: 0.4)
        case .brass:
            Look(top: RGB(234, 206, 130), mid: RGB(192, 154, 80), bottom: RGB(126, 95, 42), gloss: 0.5, nightDim: 0.46)
        case .bamboo:
            Look(top: RGB(216, 188, 124), mid: RGB(196, 166, 104), bottom: RGB(150, 122, 70), gloss: 0.1, nightDim: 0.46)
        case .moonwhite:
            Look(top: RGB(238, 240, 238), mid: RGB(219, 223, 223), bottom: RGB(172, 179, 184), gloss: 0.4, nightDim: 0.5)
        case .micarta:
            Look(top: RGB(206, 170, 112), mid: RGB(176, 136, 82), bottom: RGB(122, 88, 48), gloss: 0.15, nightDim: 0.46)
        case .ultem:
            Look(top: RGB(232, 176, 78), mid: RGB(204, 140, 44), bottom: RGB(150, 94, 22), gloss: 0.5, nightDim: 0.46)
        case .zircuti:
            Look(top: RGB(96, 98, 104), mid: RGB(58, 60, 66), bottom: RGB(30, 31, 36), gloss: 0.3, nightDim: 0.36)
        case .timascus:
            Look(top: RGB(98, 120, 206), mid: RGB(86, 74, 170), bottom: RGB(52, 46, 110), gloss: 0.35, nightDim: 0.44)
        case .superconductor:
            Look(top: RGB(214, 146, 104), mid: RGB(184, 112, 76), bottom: RGB(120, 68, 44), gloss: 0.35, nightDim: 0.46)
        }
    }

    /// 从应用包里读一张 PNG。没有就返回 nil。
    private static func bundleImage(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// 这种材质的实物贴图，已经裁成胶囊形。没有就返回 nil。
    static func photo(_ material: HeadMaterial) -> CGImage? {
        bundleImage("head_\(material.rawValue)")
    }

    /// 每一列不透明像素的个数。用来在抠好的实物图里找出粗细变化的位置。
    private static func columnHeights(_ photo: CGImage) -> [Int] {
        let width = photo.width, height = photo.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return [] }
        context.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
        return (0..<width).map { x in
            (0..<height).reduce(0) { $0 + (pixels[($1 * width + x) * 4 + 3] > 128 ? 1 : 0) }
        }
    }

    /// 把一张图画进 y 向下的画布里（贴图时要翻回去）。
    private static func draw(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    /// 黑夜：把已经画好的东西整体压暗，只作用在有内容的地方。
    private static func dimForNight(_ context: CGContext, in rect: CGRect, alpha: CGFloat = 0.62) {
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setBlendMode(.sourceAtop)
        context.setFillColor(CGColor(srgbRed: 0.05, green: 0.045, blue: 0.04, alpha: alpha))
        context.fill(rect)
        context.setBlendMode(.normal)
    }

    /// 可以选的材质：墨黑是代码画的，其余要有实物贴图才列出来。
    static let availableMaterials: [HeadMaterial] = HeadMaterial.allCases.filter { $0 == .ink || photo($0) != nil }

    static var pillCanvas: CGSize {
        CGSize(
            width: CarriageMetrics.pillWidth + CarriageMetrics.pad * 2,
            height: CarriageMetrics.pillHeight + CarriageMetrics.pad * 2
        )
    }

    static func pill(_ material: HeadMaterial, night: Bool, scale: CGFloat) -> CGImage? {
        let m = CarriageMetrics.self
        let look = look(material)
        let photo = photo(material)
        return Draw.image(size: pillCanvas, scale: scale) { context in
            let rect = CGRect(x: m.pad, y: m.pad, width: m.pillWidth, height: m.pillHeight)
            let radius = m.pillHeight / 2
            let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

            // 滑轨穿进灯头的地方各套一个钢环，不让滑轨像是硬插进去的
            drawFerrules(around: rect, night: night, scale: scale, context: context)

            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 0, height: -6 * scale), blur: 11 * scale,
                color: CGColor(gray: 0, alpha: night ? 0.6 : 0.4)
            )
            context.addPath(path)
            context.setFillColor(look.mid.cgColor())
            context.fillPath()
            context.restoreGState()

            context.saveGState()
            context.addPath(path)
            context.clip()
            Draw.verticalGradient(context, in: rect, stops: [
                (0, look.top.cgColor()), (0.5, look.mid.cgColor()), (1, look.bottom.cgColor()),
            ])
            if let photo {
                // 贴图自带真实的光影，直接铺满；画布是 y 向下的，贴图时翻回去
                context.saveGState()
                context.translateBy(x: rect.minX, y: rect.maxY)
                context.scaleBy(x: 1, y: -1)
                context.interpolationQuality = .high
                context.draw(photo, in: CGRect(origin: .zero, size: rect.size))
                context.restoreGState()
            } else {
                drawPattern(material, in: rect, context: context)
            }

            if material.isTranslucent {
                // 半透明的材质能清楚看到里面穿过去的滑轨：一根深色的杆，比外面的略粗（材质有放大作用），
                // 边缘稍微发虚，顶上一线反光，底下一道暗边
                let rod = CGRect(
                    x: rect.minX, y: rect.midY - m.railHeight / 2 - 2, width: rect.width, height: m.railHeight + 4
                )
                let tint = RGB(34, 16, 4)
                Draw.verticalGradient(context, in: rod, stops: [
                    (0, tint.cgColor(alpha: 0)), (0.1, tint.cgColor(alpha: 0.62)), (0.3, tint.cgColor(alpha: 0.74)),
                    (0.7, tint.cgColor(alpha: 0.86)), (0.92, tint.cgColor(alpha: 0.7)), (1, tint.cgColor(alpha: 0)),
                ])
                let glint = CGRect(x: rect.minX, y: rod.minY + 4, width: rect.width, height: 3.2)
                Draw.verticalGradient(context, in: glint, stops: [
                    (0, Draw.gray(1, 0)), (0.5, RGB(255, 214, 150).cgColor(alpha: 0.5)), (1, Draw.gray(1, 0)),
                ])
                // 杆上下两侧被它挡出来的一圈亮边：光从杆的两边绕过来
                for y in [rod.minY - 3.5, rod.maxY + 0.5] {
                    let halo = CGRect(x: rect.minX, y: y, width: rect.width, height: 3)
                    Draw.verticalGradient(context, in: halo, stops: [
                        (0, Draw.gray(1, 0)), (0.5, RGB(255, 222, 150).cgColor(alpha: 0.22)), (1, Draw.gray(1, 0)),
                    ])
                }
            }

            if material != .ink, photo == nil {
                // 圆柱的明暗：上亮下暗
                Draw.verticalGradient(context, in: rect, stops: [
                    (0, Draw.gray(1, 0.12)), (0.38, Draw.gray(1, 0)), (0.6, Draw.gray(0, 0)), (1, Draw.gray(0, 0.3)),
                ])
            }
            if look.gloss > 0, photo == nil {
                let band = CGRect(x: rect.minX + 16, y: rect.minY + 4, width: rect.width - 32, height: 14)
                context.saveGState()
                context.addPath(CGPath(roundedRect: band, cornerWidth: 7, cornerHeight: 7, transform: nil))
                context.clip()
                Draw.verticalGradient(context, in: band, stops: [(0, Draw.gray(1, look.gloss)), (1, Draw.gray(1, 0))])
                context.restoreGState()
            }

            // 收边：越靠近轮廓越暗，底下最重，顶上一线高光，胶囊才是鼓起来的而不是一张贴纸。
            // 做法是在轮廓外面画一圈实心，只让它的影子落进轮廓里面。
            let strength: CGFloat = material == .ink ? 0.7 : 1
            let outside = CGMutablePath()
            outside.addRect(rect.insetBy(dx: -40, dy: -40))
            outside.addPath(path)
            func innerShadow(dy: CGFloat, blur: CGFloat, _ color: CGColor) {
                context.saveGState()
                context.setShadow(offset: CGSize(width: 0, height: dy * scale), blur: blur * scale, color: color)
                context.addPath(outside)
                context.setFillColor(Draw.gray(0))
                context.fillPath(using: .evenOdd)
                context.restoreGState()
            }
            innerShadow(dy: 0, blur: 4.5, Draw.gray(0, 0.5 * strength))
            innerShadow(dy: 3, blur: 6, Draw.gray(0, 0.55 * strength))
            innerShadow(dy: -1.2, blur: 1.4, Draw.gray(1, (night ? 0.3 : 0.6) * strength))
            context.restoreGState()

            // 轮廓线：一道很细的暗边，把形状收干净
            context.addPath(path)
            context.setStrokeColor(Draw.gray(0, 0.45))
            context.setLineWidth(0.6)
            context.strokePath()

            if night, photo != nil || look.nightDim > 0 {
                context.saveGState()
                context.addPath(path)
                context.clip()
                let dim = photo != nil ? max(look.nightDim, 0.48) : look.nightDim
                context.setFillColor(CGColor(srgbRed: 0.05, green: 0.045, blue: 0.04, alpha: dim))
                context.fill(rect)
                context.restoreGState()
            }

            // 指示灯：一圈金属座，里面是凹下去的槽
            for i in 0..<3 {
                let center = CGPoint(x: m.pad + 26 + CGFloat(i) * 19, y: m.pad + m.pillHeight / 2)
                let seat = CGRect(x: center.x - 7, y: center.y - 7, width: 14, height: 14)
                context.saveGState()
                context.addEllipse(in: seat)
                context.clip()
                Draw.verticalGradient(context, in: seat, stops: [
                    (0, Draw.gray(night ? 0.16 : 0.3)), (1, Draw.gray(night ? 0.32 : 0.62)),
                ])
                context.restoreGState()
                context.setFillColor(Draw.gray(0.04))
                context.fillEllipse(in: seat.insetBy(dx: 1.3, dy: 1.3))
            }
        }
    }

    /// 灯头两端套在滑轨上的钢环。
    private static func drawFerrules(around rect: CGRect, night: Bool, scale: CGFloat, context: CGContext) {
        let height = CarriageMetrics.railHeight + 7
        let tones: [CGFloat] = night ? [0.26, 0.13, 0.05] : [0.74, 0.46, 0.2]
        for x in [rect.minX - 5, rect.maxX - 6] {
            let ring = CGRect(x: x, y: rect.midY - height / 2, width: 11, height: height)
            let ringPath = CGPath(roundedRect: ring, cornerWidth: 2.2, cornerHeight: 2.2, transform: nil)
            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 0, height: -3 * scale), blur: 5 * scale, color: CGColor(gray: 0, alpha: 0.45)
            )
            context.addPath(ringPath)
            context.setFillColor(Draw.gray(tones[1]))
            context.fillPath()
            context.restoreGState()
            context.saveGState()
            context.addPath(ringPath)
            context.clip()
            Draw.verticalGradient(context, in: ring, stops: [
                (0, Draw.gray(tones[0])), (0.22, Draw.gray(tones[1])), (0.6, Draw.gray(tones[2])), (1, Draw.gray(tones[2] * 0.5)),
            ])
            // 环上车出来的两道细槽
            context.setFillColor(Draw.gray(0, 0.4))
            for groove in [ring.minX + 2.2, ring.maxX - 3] {
                context.fill(CGRect(x: groove, y: ring.minY, width: 0.8, height: ring.height))
            }
            context.setFillColor(Draw.gray(1, night ? 0.1 : 0.4))
            context.fill(CGRect(x: ring.minX, y: ring.minY + 1, width: ring.width, height: 0.8))
            context.restoreGState()
        }
    }

    // MARK: 花纹

    private static func drawPattern(_ material: HeadMaterial, in rect: CGRect, context: CGContext) {
        switch material {
        case .ink, .moonwhite, .micarta, .ultem, .zircuti, .timascus, .superconductor:
            break
        case .celadon:
            crackle(in: rect, context: context)
        case .lacquer:
            cloudScrolls(in: rect, context: context)
        case .porcelain:
            vine(in: rect, context: context)
        case .walnut:
            woodGrain(in: rect, context: context)
        case .brass:
            brushed(in: rect, context: context)
        case .bamboo:
            weave(in: rect, context: context)
        }
    }

    /// 青瓷的开片：釉面上细细的冰裂纹。
    private static func crackle(in rect: CGRect, context: CGContext) {
        var rng = SplitMix64(state: 0xCE1A)
        context.setLineWidth(0.5)
        context.setLineJoin(.round)
        for _ in 0..<18 {
            var point = CGPoint(
                x: CGFloat.random(in: rect.minX...rect.maxX, using: &rng),
                y: CGFloat.random(in: rect.minY...rect.maxY, using: &rng)
            )
            var angle = CGFloat.random(in: 0..<(2 * .pi), using: &rng)
            context.move(to: point)
            for _ in 0..<Int.random(in: 2...4, using: &rng) {
                angle += CGFloat.random(in: -0.9...0.9, using: &rng)
                let length = CGFloat.random(in: 6...15, using: &rng)
                point = CGPoint(x: point.x + cos(angle) * length, y: point.y + sin(angle) * length)
                context.addLine(to: point)
            }
            context.setStrokeColor(RGB(64, 100, 92).cgColor(alpha: CGFloat.random(in: 0.12...0.26, using: &rng)))
            context.strokePath()
        }
    }

    /// 朱漆上刻的卷云：几个方向交替的螺旋，暗线加亮线做出浮雕感。
    private static func cloudScrolls(in rect: CGRect, context: CGContext) {
        let scrolls: [(x: CGFloat, y: CGFloat, radius: CGFloat, start: CGFloat, clockwise: Bool)] = [
            (14, 34, 9, 2.6, true), (36, 15, 10, 0.4, false), (58, 40, 10.5, 3.4, true),
            (80, 17, 11, 0.2, false), (103, 38, 10.5, 3.0, true), (124, 19, 8.5, 0.6, false),
        ]
        context.setLineCap(.round)
        context.setLineJoin(.round)
        for scroll in scrolls {
            let center = CGPoint(x: rect.minX + scroll.x, y: rect.minY + scroll.y)
            let spiral = CGMutablePath()
            let segments = 40
            for i in 0...segments {
                let t = CGFloat(i) / CGFloat(segments)
                // 外圈拖出一条尾巴，往里收成一个小圆头
                let radius = scroll.radius * (1.25 - 1.08 * t)
                let angle = scroll.start + (scroll.clockwise ? 1 : -1) * t * 2 * .pi * 1.45
                let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                if i == 0 { spiral.move(to: point) } else { spiral.addLine(to: point) }
            }
            var shade = CGAffineTransform(translationX: 0.6, y: 0.8)
            var light = CGAffineTransform(translationX: -0.5, y: -0.7)
            if let shadePath = spiral.copy(using: &shade) {
                context.addPath(shadePath)
                context.setStrokeColor(RGB(70, 6, 8).cgColor(alpha: 0.6))
                context.setLineWidth(2.2)
                context.strokePath()
            }
            if let lightPath = spiral.copy(using: &light) {
                context.addPath(lightPath)
                context.setStrokeColor(RGB(255, 150, 124).cgColor(alpha: 0.5))
                context.setLineWidth(0.9)
                context.strokePath()
            }
        }
    }

    /// 青花：一根缠枝，两侧生叶，开三朵小花。
    private static func vine(in rect: CGRect, context: CGContext) {
        let blue = RGB(28, 62, 152)
        func stemPoint(_ t: CGFloat) -> CGPoint {
            CGPoint(
                x: rect.minX + 6 + t * (rect.width - 12),
                y: rect.midY + sin(t * .pi * 3.1 + 0.5) * 11.5
            )
        }
        func tangent(_ t: CGFloat) -> CGFloat {
            let a = stemPoint(t), b = stemPoint(t + 0.01)
            return atan2(b.y - a.y, b.x - a.x)
        }

        // 两端各两道弦纹
        context.setFillColor(blue.cgColor(alpha: 0.7))
        for x in [rect.minX + 9, rect.minX + 12.5, rect.maxX - 13.5, rect.maxX - 10] {
            context.fill(CGRect(x: x, y: rect.minY, width: 1, height: rect.height))
        }

        let stem = CGMutablePath()
        stem.move(to: stemPoint(0.06))
        for i in 1...60 {
            stem.addLine(to: stemPoint(0.06 + 0.88 * CGFloat(i) / 60))
        }
        context.addPath(stem)
        context.setStrokeColor(blue.cgColor(alpha: 0.85))
        context.setLineWidth(1.3)
        context.setLineCap(.round)
        context.strokePath()

        for i in 0..<12 {
            let t = 0.1 + 0.8 * (CGFloat(i) + 0.5) / 12
            let origin = stemPoint(t)
            let side: CGFloat = i.isMultiple(of: 2) ? 1 : -1
            let angle = tangent(t) + side * 1.0
            let length = 8.5 + CGFloat(i % 3) * 1.6
            let tip = CGPoint(x: origin.x + cos(angle) * length, y: origin.y + sin(angle) * length)
            let normal = CGPoint(x: -sin(angle) * length * 0.3, y: cos(angle) * length * 0.3)
            let middle = CGPoint(x: (origin.x + tip.x) / 2, y: (origin.y + tip.y) / 2)
            let leaf = CGMutablePath()
            leaf.move(to: origin)
            leaf.addQuadCurve(to: tip, control: CGPoint(x: middle.x + normal.x, y: middle.y + normal.y))
            leaf.addQuadCurve(to: origin, control: CGPoint(x: middle.x - normal.x, y: middle.y - normal.y))
            context.addPath(leaf)
            context.setFillColor(blue.cgColor(alpha: i % 3 == 0 ? 0.62 : 0.82))
            context.fillPath()
            context.move(to: origin)
            context.addLine(to: tip)
            context.setStrokeColor(Draw.gray(1, 0.45))
            context.setLineWidth(0.5)
            context.strokePath()
        }

        for (t, side) in [(0.27, -1.0), (0.6, 1.0), (0.9, -1.0)] as [(CGFloat, CGFloat)] {
            let base = stemPoint(t)
            let angle = tangent(t) + side * .pi / 2
            let center = CGPoint(x: base.x + cos(angle) * 7.5, y: base.y + sin(angle) * 7.5)
            for petal in 0..<5 {
                let a = CGFloat(petal) / 5 * 2 * .pi + 0.3
                context.saveGState()
                context.translateBy(x: center.x + cos(a) * 3.3, y: center.y + sin(a) * 3.3)
                context.rotate(by: a)
                context.setFillColor(blue.cgColor(alpha: 0.88))
                context.fillEllipse(in: CGRect(x: -2.4, y: -1.7, width: 4.8, height: 3.4))
                context.restoreGState()
            }
            context.setFillColor(Draw.gray(1, 0.95))
            context.fillEllipse(in: CGRect(x: center.x - 1.3, y: center.y - 1.3, width: 2.6, height: 2.6))
        }
    }

    /// 胡桃木：深浅不一的顺纹，靠右嵌一道铜线。
    private static func woodGrain(in rect: CGRect, context: CGContext) {
        var rng = SplitMix64(state: 0x3A17)
        for i in 0..<40 {
            let y = CGFloat.random(in: rect.minY...rect.maxY, using: &rng)
            let amplitude = CGFloat.random(in: 0.4...2.2, using: &rng)
            let phase = CGFloat.random(in: 0...6.28, using: &rng)
            let frequency = CGFloat.random(in: 0.03...0.07, using: &rng)
            let line = CGMutablePath()
            var x = rect.minX
            line.move(to: CGPoint(x: x, y: y + sin(x * frequency + phase) * amplitude))
            while x < rect.maxX {
                x += 4
                line.addLine(to: CGPoint(x: x, y: y + sin(x * frequency + phase) * amplitude))
            }
            let color = i % 4 == 0 ? RGB(182, 132, 90) : RGB(40, 22, 12)
            context.addPath(line)
            context.setStrokeColor(color.cgColor(alpha: CGFloat.random(in: 0.10...0.34, using: &rng)))
            context.setLineWidth(CGFloat.random(in: 0.4...1.3, using: &rng))
            context.strokePath()
        }
        let x = rect.maxX - 30
        context.setFillColor(RGB(222, 188, 120).cgColor())
        context.fill(CGRect(x: x, y: rect.minY, width: 2, height: rect.height))
        context.setFillColor(Draw.gray(1, 0.4))
        context.fill(CGRect(x: x, y: rect.minY, width: 0.6, height: rect.height))
    }

    /// 黄铜：横向的拉丝。
    private static func brushed(in rect: CGRect, context: CGContext) {
        var rng = SplitMix64(state: 0xB8A5)
        for i in 0..<80 {
            let y = CGFloat.random(in: rect.minY...rect.maxY, using: &rng)
            context.setFillColor(Draw.gray(i.isMultiple(of: 2) ? 1 : 0, CGFloat.random(in: 0.04...0.11, using: &rng)))
            context.fill(CGRect(x: rect.minX, y: y, width: rect.width, height: CGFloat.random(in: 0.3...0.9, using: &rng)))
        }
    }

    /// 竹编：横竖篾片一压一挑。
    private static func weave(in rect: CGRect, context: CGContext) {
        let cell: CGFloat = 8
        let columns = Int((rect.width / cell).rounded(.up))
        let rows = Int((rect.height / cell).rounded(.up))
        for row in 0..<rows {
            for column in 0..<columns {
                let frame = CGRect(
                    x: rect.minX + CGFloat(column) * cell, y: rect.minY + CGFloat(row) * cell,
                    width: cell, height: cell
                )
                let horizontal = (row + column).isMultiple(of: 2)
                context.setFillColor((horizontal ? RGB(228, 202, 140) : RGB(188, 156, 94)).cgColor())
                context.fill(frame.insetBy(dx: horizontal ? 0 : 0.7, dy: horizontal ? 0.7 : 0))
                // 篾片压下去的那一边留一道暗影，中间一道浅色的竹丝
                context.setFillColor(RGB(96, 70, 30).cgColor(alpha: 0.4))
                if horizontal {
                    context.fill(CGRect(x: frame.minX, y: frame.maxY - 1.4, width: cell, height: 0.9))
                    context.setFillColor(Draw.gray(1, 0.2))
                    context.fill(CGRect(x: frame.minX, y: frame.minY + 2.2, width: cell, height: 0.6))
                } else {
                    context.fill(CGRect(x: frame.maxX - 1.4, y: frame.minY, width: 0.9, height: cell))
                    context.setFillColor(Draw.gray(1, 0.14))
                    context.fill(CGRect(x: frame.minX + 2.2, y: frame.minY, width: 0.6, height: cell))
                }
            }
        }
    }

    // MARK: 导字板

    /// 导字板图里，横梁顶上留给定位点的高度。
    static let tbarTop: CGFloat = 8
    /// 立柱往灯头里多伸的一截：打字头向上击打时整根抬起，这一截从灯头里露出来，不会断开。
    static let tbarHidden: CGFloat = 30

    static var tbarCanvas: CGSize {
        CGSize(
            width: CarriageMetrics.capWidth + 16,
            height: tbarTop + CarriageMetrics.tHeight + tbarHidden
        )
    }

    /// 横梁正上方的小定位点：下一个字就打在它对着的位置。
    private static func drawIndexDot(_ context: CGContext, night: Bool) {
        let center = CGPoint(x: tbarCanvas.width / 2 - CarriageMetrics.dotOffset, y: tbarTop - 4.2)
        context.setFillColor(Draw.gray(night ? 0.05 : 0.2, 0.9))
        context.fillEllipse(in: CGRect(x: center.x - 1.3, y: center.y - 1.3, width: 2.6, height: 2.6))
    }

    /// 导字板的实物照片（透明底）。没有就返回 nil，用代码画。
    private static func tbarPhoto() -> CGImage? {
        guard let url = Bundle.main.url(forResource: "tbar", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// 照片里横梁和立柱各占哪一块（像素）。按透明度扫出来：从上往下，哪一行开始变窄，横梁就到哪。
    private static func tbarParts(_ photo: CGImage) -> (bar: CGRect, stem: CGRect)? {
        let width = photo.width, height = photo.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
        func span(_ row: Int) -> ClosedRange<Int>? {
            var first: Int?, last: Int?
            for x in 0..<width where pixels[(row * width + x) * 4 + 3] > 128 {
                if first == nil { first = x }
                last = x
            }
            guard let first, let last else { return nil }
            return first...last
        }
        guard let barBottom = (0..<height).first(where: { (span($0)?.count ?? 0) < width / 2 }),
              barBottom > 4, let stem = span((barBottom + height) / 2) else { return nil }
        // 各往里收两个像素，避开抠图的毛边
        return (
            CGRect(x: 2, y: 2, width: width - 4, height: barBottom - 4),
            CGRect(x: stem.lowerBound + 2, y: barBottom, width: stem.count - 4, height: height - barBottom - 2)
        )
    }

    /// 用实物照片画导字板：形状和粗细还是原来的，横梁、立柱分别贴上照片里对应的那一块，
    /// 拉丝的钢面和倒角的高光就都带过来了。
    private static func drawTbarPhoto(_ photo: CGImage, night: Bool, context: CGContext) -> Bool {
        let m = CarriageMetrics.self
        let size = tbarCanvas
        guard let parts = tbarParts(photo),
              let barImage = photo.cropping(to: parts.bar), let stemImage = photo.cropping(to: parts.stem)
        else { return false }
        let cap = CGRect(x: (size.width - m.capWidth) / 2, y: tbarTop, width: m.capWidth, height: m.capHeight + 1)
        let stem = CGRect(
            x: size.width / 2 - m.stemWidth / 2, y: cap.maxY - 0.5,
            width: m.stemWidth, height: size.height - cap.maxY + 0.5
        )
        func draw(_ image: CGImage, in rect: CGRect) {
            // 画布是 y 向下的，贴图时翻回去
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(origin: .zero, size: rect.size))
            context.restoreGState()
        }
        context.interpolationQuality = .high
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        draw(stemImage, in: stem)
        context.saveGState()
        context.addPath(CGPath(roundedRect: cap, cornerWidth: 1.2, cornerHeight: 1.2, transform: nil))
        context.clip()
        draw(barImage, in: cap)
        context.restoreGState()
        drawIndexDot(context, night: night)
        if night {
            // 黑夜里它背着光，只剩一个暗影；灯口的暖光从下面给它镶一道边
            context.setBlendMode(.sourceAtop)
            context.setFillColor(CGColor(srgbRed: 0.03, green: 0.028, blue: 0.025, alpha: 0.7))
            context.fill(CGRect(origin: .zero, size: size))
            // 暖光从灯口往上渐弱；灯口以下藏在灯头里的那一截全是暖色
            let lampY = tbarTop + m.tHeight
            let glow = CGRect(x: 0, y: lampY - 18, width: size.width, height: 18)
            context.saveGState()
            context.clip(to: glow)
            Draw.verticalGradient(context, in: glow, stops: [
                (0, Theme.amberRGB.cgColor(alpha: 0)), (1, Theme.amberRGB.cgColor(alpha: 0.55)),
            ])
            context.restoreGState()
            context.setFillColor(Theme.amberRGB.cgColor(alpha: 0.55))
            context.fill(CGRect(x: 0, y: lampY, width: size.width, height: size.height - lampY))
            context.setBlendMode(.normal)
        }
        context.endTransparencyLayer()
        return true
    }

    /// T 形导字板：黑夜里是一道黑影，白天是磨砂的钢色。
    static func tbar(night: Bool, scale: CGFloat) -> CGImage? {
        let m = CarriageMetrics.self
        let size = tbarCanvas
        let photo = tbarPhoto()
        return Draw.image(size: size, scale: scale) { context in
            if let photo {
                context.saveGState()
                context.setShadow(
                    offset: CGSize(width: 0, height: -1.5 * scale), blur: 3 * scale,
                    color: CGColor(gray: 0, alpha: night ? 0.5 : 0.36)
                )
                let drawn = drawTbarPhoto(photo, night: night, context: context)
                context.restoreGState()
                if drawn { return }
            }
            let cap = CGRect(x: (size.width - m.capWidth) / 2, y: tbarTop, width: m.capWidth, height: m.capHeight)
            let stem = CGRect(
                x: size.width / 2 - m.stemWidth / 2, y: cap.maxY - 1,
                width: m.stemWidth, height: size.height - cap.maxY + 1
            )
            let capPath = CGPath(roundedRect: cap, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil)
            context.setShadow(
                offset: CGSize(width: 0, height: -1.5 * scale), blur: 3 * scale,
                color: CGColor(gray: 0, alpha: night ? 0.45 : 0.3)
            )
            context.setFillColor(Draw.gray(night ? 0.045 : 0.42))
            context.addPath(capPath)
            context.addRect(stem)
            context.fillPath()
            context.setShadow(offset: .zero, blur: 0, color: nil)

            if !night {
                context.saveGState()
                context.addPath(capPath)
                context.clip()
                Draw.verticalGradient(context, in: cap, stops: [
                    (0, Draw.gray(0.62)), (0.5, Draw.gray(0.4)), (1, Draw.gray(0.2)),
                ])
                context.restoreGState()
                context.saveGState()
                context.clip(to: stem.offsetBy(dx: 0, dy: 1))
                Draw.verticalGradient(context, in: stem, stops: [(0, Draw.gray(0.36)), (1, Draw.gray(0.5))])
                context.restoreGState()
            }
            context.setFillColor(Draw.gray(1, night ? 0.1 : 0.4))
            context.fill(CGRect(x: cap.minX + 1, y: cap.minY + 0.5, width: cap.width - 2, height: 0.75))
            context.fill(CGRect(x: stem.minX + 1, y: cap.maxY, width: 1, height: stem.height))
        }
    }

    // MARK: 滑轨

    /// 实物滑轨图怎么切：左卡箍到哪一列为止、右卡箍从哪一列开始、杆身有多粗（都是像素）。
    private static func railSlices(_ photo: CGImage) -> (left: Int, right: Int, rod: Int)? {
        let heights = columnHeights(photo)
        guard heights.count == photo.width, photo.width > 40 else { return nil }
        // 杆身的粗细取中间一段的中位数；比它明显粗的两头就是卡箍
        let middle = heights[(photo.width * 2 / 5)..<(photo.width * 3 / 5)].sorted()
        let rod = middle[middle.count / 2]
        guard rod > 4 else { return nil }
        // 从中间往两头找：第一处比杆身粗的地方就是卡箍的起点，杆身到它前面一点为止
        let thick = { (x: Int) in heights[x] * 100 > rod * 107 }
        var left = photo.width / 2
        while left > 0, !thick(left) { left -= 1 }
        var right = photo.width / 2
        while right < photo.width - 1, !thick(right) { right += 1 }
        left += 6
        right -= 6
        return left < right ? (left, right, rod) : nil
    }

    /// 用实物照片画滑轨：只取中间的杆身拉满整个宽度。两端的滚轮是单独的层（见 `knobKnurl`），要能转。
    private static func railFromPhoto(_ photo: CGImage, width: CGFloat, night: Bool, scale: CGFloat) -> CGImage? {
        let m = CarriageMetrics.self
        guard let slices = railSlices(photo),
              let middleImage = photo.cropping(to: CGRect(
                x: slices.left, y: 0, width: slices.right - slices.left, height: photo.height
              )) else { return nil }
        let unit = m.railHeight / CGFloat(slices.rod)          // 每个像素合多少点
        let drawnHeight = CGFloat(photo.height) * unit
        let size = CGSize(width: width + m.pad * 2, height: max(m.capHeightOnRail, drawnHeight) + m.pad * 2)
        return Draw.image(size: size, scale: scale) { context in
            context.interpolationQuality = .high
            context.setShadow(
                offset: CGSize(width: 0, height: -5 * scale), blur: 9 * scale,
                color: CGColor(gray: 0, alpha: night ? 0.6 : 0.36)
            )
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(middleImage, in: CGRect(
                x: m.pad, y: (size.height - drawnHeight) / 2, width: width, height: drawnHeight
            ), context: context)
            if night { dimForNight(context, in: CGRect(origin: .zero, size: size), alpha: 0.66) }
            context.endTransparencyLayer()
        }
    }

    // MARK: 滚轮

    /// 滑轨两端的滚轮：黑色滚花的小圆柱，没有金属堵头。纸往上走，它跟着转。
    static let knobSize = CGSize(width: 24, height: 38)
    /// 滚花纹路竖向重复一次的距离。滚轮转动就是把纹路按这个周期循环上移。
    static let knobPeriod: CGFloat = 4

    /// 滚花：两个方向的斜纹交叉成小菱形。比滚轮高出一个周期，移动一个周期后首尾相接。
    static func knobKnurl(night: Bool, scale: CGFloat) -> CGImage? {
        let size = CGSize(width: knobSize.width, height: knobSize.height + knobPeriod * 2)
        let k: CGFloat = night ? 0.6 : 1
        return Draw.image(size: size, scale: scale) { context in
            context.setFillColor(Draw.gray(0.085 * k))
            context.fill(CGRect(origin: .zero, size: size))
            func lines(offset: CGFloat) {
                var y = -size.width - knobPeriod
                while y < size.height + size.width {
                    context.move(to: CGPoint(x: 0, y: y + offset))
                    context.addLine(to: CGPoint(x: size.width, y: y + size.width + offset))
                    context.move(to: CGPoint(x: 0, y: y + size.width + offset))
                    context.addLine(to: CGPoint(x: size.width, y: y + offset))
                    y += knobPeriod
                }
            }
            // 每道纹先画一条亮线，再往下错开一点画暗线，就有了凸起的小菱形
            context.setLineWidth(0.9)
            lines(offset: 0)
            context.setStrokeColor(Draw.gray(0.3 * k))
            context.strokePath()
            lines(offset: 0.8)
            context.setStrokeColor(Draw.gray(0.01))
            context.strokePath()
        }
    }

    /// 盖在滚花上面不动的那一层：圆柱的明暗（上亮下暗）和两侧的倒角。
    static func knobShade(night: Bool, scale: CGFloat) -> CGImage? {
        let size = knobSize
        return Draw.image(size: size, scale: scale) { context in
            let rect = CGRect(origin: .zero, size: size)
            Draw.verticalGradient(context, in: rect, stops: [
                (0, Draw.gray(0, 0.5)), (0.1, Draw.gray(1, night ? 0.06 : 0.2)), (0.24, Draw.gray(1, night ? 0.03 : 0.1)),
                (0.5, Draw.gray(0, 0.12)), (0.82, Draw.gray(0, 0.62)), (1, Draw.gray(0, 0.82)),
            ])
            // 两侧的倒角：深色的光边，不是银色的堵头
            for x in [0, size.width - 2.6] as [CGFloat] {
                let edge = CGRect(x: x, y: 0, width: 2.6, height: size.height)
                context.saveGState()
                context.clip(to: edge)
                Draw.verticalGradient(context, in: edge, stops: [
                    (0, Draw.gray(night ? 0.06 : 0.1)), (0.16, Draw.gray(night ? 0.14 : 0.3)),
                    (0.5, Draw.gray(night ? 0.07 : 0.13)), (1, Draw.gray(0.02)),
                ])
                context.restoreGState()
            }
            context.setFillColor(Draw.gray(0, 0.6))
            context.fill(CGRect(x: 2.6, y: 0, width: 0.6, height: size.height))
            context.fill(CGRect(x: size.width - 3.2, y: 0, width: 0.6, height: size.height))
        }
    }

    /// 滑轨图的高度（点）。有实物图时卡箍可能比默认的高，摆放时要按实际高度居中。
    static func rail(width: CGFloat, night: Bool, scale: CGFloat) -> CGImage? {
        if let photo = bundleImage("rail"), let image = railFromPhoto(photo, width: width, night: night, scale: scale) {
            return image
        }
        let m = CarriageMetrics.self
        let size = CGSize(width: width + m.pad * 2, height: m.capHeightOnRail + m.pad * 2)
        // 磨过的钢杆：顶上一条窄高光，往下是暗的芯，贴底又被纸面映亮一点
        let k: CGFloat = night ? 0.36 : 1
        let stops: [(CGFloat, CGFloat)] = [
            (0, 0.40), (0.10, 0.70), (0.2, 0.86), (0.3, 0.56), (0.55, 0.26), (0.8, 0.13), (0.93, 0.2), (1, 0.1),
        ]
        return Draw.image(size: size, scale: scale) { context in
            let rect = CGRect(
                x: m.pad, y: size.height / 2 - m.railHeight / 2, width: width, height: m.railHeight
            )
            // 落在纸上的影子
            context.saveGState()
            context.setShadow(
                offset: CGSize(width: 0, height: -5 * scale), blur: 9 * scale,
                color: CGColor(gray: 0, alpha: night ? 0.6 : 0.36)
            )
            context.setFillColor(Draw.gray(0.2 * k))
            context.fill(rect)
            context.restoreGState()

            context.saveGState()
            context.clip(to: rect)
            Draw.verticalGradient(context, in: rect, stops: stops.map { ($0.0, Draw.gray($0.1 * k)) })
            // 车床留下的细纹：一圈一圈的，从侧面看是密密的竖线
            var rng = SplitMix64(state: 0x8A11)
            var x = rect.minX
            while x < rect.maxX {
                let alpha = CGFloat.random(in: 0...0.07, using: &rng)
                context.setFillColor(Draw.gray(Bool.random(using: &rng) ? 1 : 0, alpha))
                context.fill(CGRect(x: x, y: rect.minY, width: 0.5, height: rect.height))
                x += CGFloat.random(in: 0.5...1.6, using: &rng)
            }
            // 上下各一道细线收边
            context.setFillColor(Draw.gray(0, 0.5))
            context.fill(CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: 0.6))
            context.fill(CGRect(x: rect.minX, y: rect.maxY - 0.6, width: rect.width, height: 0.6))
            context.restoreGState()

            // 两端的卡箍：滚花的钢环，边上倒角
            for x in [rect.minX, rect.maxX - 16] {
                let cap = CGRect(
                    x: x, y: size.height / 2 - m.capHeightOnRail / 2, width: 16, height: m.capHeightOnRail
                )
                let capPath = CGPath(roundedRect: cap, cornerWidth: 2.5, cornerHeight: 2.5, transform: nil)
                context.saveGState()
                context.setShadow(
                    offset: CGSize(width: 0, height: -4 * scale), blur: 7 * scale,
                    color: CGColor(gray: 0, alpha: night ? 0.55 : 0.4)
                )
                context.addPath(capPath)
                context.setFillColor(Draw.gray(0.2 * k))
                context.fillPath()
                context.restoreGState()

                context.saveGState()
                context.addPath(capPath)
                context.clip()
                Draw.verticalGradient(context, in: cap, stops: [
                    (0, Draw.gray(0.5 * k)), (0.14, Draw.gray(0.62 * k)), (0.34, Draw.gray(0.36 * k)),
                    (0.7, Draw.gray(0.16 * k)), (1, Draw.gray(0.07 * k)),
                ])
                // 滚花：两个方向的斜纹交叉成小菱形
                let knurl = cap.insetBy(dx: 3, dy: 0)
                context.saveGState()
                context.clip(to: knurl)
                context.setLineWidth(0.5)
                var offset = -cap.height
                while offset < cap.width + cap.height {
                    context.move(to: CGPoint(x: cap.minX + offset, y: cap.minY))
                    context.addLine(to: CGPoint(x: cap.minX + offset + cap.height * 0.6, y: cap.maxY))
                    context.move(to: CGPoint(x: cap.minX + offset + cap.height * 0.6, y: cap.minY))
                    context.addLine(to: CGPoint(x: cap.minX + offset, y: cap.maxY))
                    offset += 2.2
                }
                context.setStrokeColor(Draw.gray(0, 0.45))
                context.strokePath()
                context.restoreGState()
                // 两侧的倒角和顶上的高光
                context.setFillColor(Draw.gray(1, night ? 0.08 : 0.28))
                context.fill(CGRect(x: cap.minX + 0.6, y: cap.minY, width: 1, height: cap.height))
                context.fill(CGRect(x: cap.maxX - 3, y: cap.minY, width: 0.8, height: cap.height))
                context.fill(CGRect(x: cap.minX, y: cap.minY + 0.8, width: cap.width, height: 0.8))
                context.setFillColor(Draw.gray(0, 0.4))
                context.fill(CGRect(x: cap.minX + 2.4, y: cap.minY, width: 0.6, height: cap.height))
                context.fill(CGRect(x: cap.maxX - 2, y: cap.minY, width: 0.6, height: cap.height))
                context.restoreGState()
                context.addPath(capPath)
                context.setStrokeColor(Draw.gray(0, 0.5))
                context.setLineWidth(0.6)
                context.strokePath()
            }
        }
    }

    // MARK: 挂饰

    // 挂法照真实的挂坠来：一个黄铜环套在滑轨上（环绕着杆，从正面看是一个很窄的椭圆，
    // 前半圈压在杆的前面，后半圈被杆挡住），环的底部垂在杆下面；吊坠顶上自带的小环穿在这个环里，
    // 两个环互相扣着，吊坠可以绕着扣住的那一点摆动。

    /// 套环那张图的画布。滑轨的中心线在 `bailRailY`，吊坠扣在 `bailLinkY`。
    static let bailCanvas = CGSize(width: 20, height: 44)
    static let bailRailY: CGFloat = 14
    static let bailLinkY: CGFloat = 33.4

    /// 吊坠那张图的画布。吊坠顶上小环的内沿（被套环勾住的那一点）在 `pendantLink`，摆动绕着它转。
    static let pendantCanvas = CGSize(width: 84, height: 150)
    static let pendantLink = CGPoint(x: 42, y: 6)

    /// 套在滑轨上的黄铜环。
    static func bail(night: Bool, scale: CGFloat) -> CGImage? {
        let size = bailCanvas
        let half = CarriageMetrics.railHeight / 2
        return Draw.image(size: size, scale: scale) { context in
            let ring = CGRect(x: size.width / 2 - 3.6, y: bailRailY - half - 2.4, width: 7.2, height: 0)
                .union(CGRect(x: size.width / 2 - 3.6, y: bailLinkY + 1.7, width: 7.2, height: 0))
            let path = CGPath(ellipseIn: ring, transform: nil)
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            func stroke(_ color: CGColor, width: CGFloat, dx: CGFloat = 0) {
                context.saveGState()
                context.translateBy(x: dx, y: 0)
                context.addPath(path)
                context.setStrokeColor(color)
                context.setLineWidth(width)
                context.strokePath()
                context.restoreGState()
            }
            // 前半圈（左边）：完整的，压在杆和吊坠小环的前面
            context.saveGState()
            context.clip(to: CGRect(x: 0, y: 0, width: size.width / 2, height: size.height))
            context.setShadow(offset: .zero, blur: 2 * scale, color: CGColor(gray: 0, alpha: 0.5))
            stroke(RGB(150, 112, 48).cgColor(), width: 2.1)
            context.setShadow(offset: .zero, blur: 0, color: nil)
            stroke(RGB(236, 204, 132).cgColor(), width: 0.8, dx: -0.35)
            context.restoreGState()
            // 后半圈（右边）：被杆挡住的一段、从吊坠小环后面穿过的一段都看不见
            context.saveGState()
            context.clip(to: [
                CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: bailRailY - half),
                CGRect(x: size.width / 2, y: bailRailY + half, width: size.width / 2, height: bailLinkY - 3.4 - bailRailY - half),
                CGRect(x: size.width / 2, y: bailLinkY - 0.2, width: size.width / 2, height: 6),
            ])
            stroke(RGB(112, 82, 32).cgColor(), width: 2.1)
            stroke(RGB(190, 154, 84).cgColor(), width: 0.7, dx: 0.3)
            context.restoreGState()
            if night { dimForNight(context, in: CGRect(origin: .zero, size: size)) }
            context.endTransparencyLayer()
        }
    }

    /// 吊坠顶上那个小环在图里的位置：环顶的横向中心，和环顶那一段金属丝的粗细（像素）。
    private static func topRing(of photo: CGImage) -> (centerX: CGFloat, thickness: CGFloat)? {
        let width = photo.width, height = photo.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.draw(photo, in: CGRect(x: 0, y: 0, width: width, height: height))
        let opaque = { (x: Int, y: Int) in pixels[(y * width + x) * 4 + 3] > 128 }
        // 从上往下第三行不透明的像素，取它的中点当环的中线
        guard let firstRow = (0..<height).first(where: { y in (0..<width).contains { opaque($0, y) } }) else { return nil }
        let row = min(firstRow + 2, height - 1)
        let xs = (0..<width).filter { opaque($0, row) }
        guard let minX = xs.first, let maxX = xs.last else { return nil }
        let center = (minX + maxX) / 2
        var thickness = 0
        while firstRow + thickness < height, opaque(center, firstRow + thickness) { thickness += 1 }
        return (CGFloat(center) + 0.5, CGFloat(min(thickness, height / 10)))
    }

    /// 吊坠：实物图，顶上的小环对准 `pendantLink`。
    /// - Parameter night: 黑夜里挂饰不在灯光下，整体压暗（直接画暗，不靠半透明）。
    static func charm(_ charm: Charm, night: Bool = false, scale: CGFloat) -> CGImage? {
        guard charm != .none, let photo = bundleImage("charm_\(charm.rawValue)"), let ring = topRing(of: photo) else {
            return nil
        }
        let size = pendantCanvas
        // 高度留足，宽度另外封顶，免得又短又宽的吊坠被放得太大
        let fit = min(40 / CGFloat(photo.width), (size.height - 10) / CGFloat(photo.height))
        let drawn = CGSize(width: CGFloat(photo.width) * fit, height: CGFloat(photo.height) * fit)
        return Draw.image(size: size, scale: scale) { context in
            context.interpolationQuality = .high
            context.setShadow(
                offset: CGSize(width: 0, height: -2 * scale), blur: 3.5 * scale,
                color: CGColor(gray: 0, alpha: 0.36)
            )
            context.beginTransparencyLayer(auxiliaryInfo: nil)
            draw(photo, in: CGRect(
                x: pendantLink.x - ring.centerX * fit, y: pendantLink.y - ring.thickness * fit,
                width: drawn.width, height: drawn.height
            ), context: context)
            if night { dimForNight(context, in: CGRect(origin: .zero, size: size)) }
            context.endTransparencyLayer()
        }
    }

    // MARK: 调试

    #if DEBUG
    /// 把所有材质（白天、黑夜各一排）和挂饰画在一张图上，方便一眼看全。
    static func contactSheet(scale: CGFloat = 2) -> CGImage? {
        let materials = HeadMaterial.allCases
        let charms = Charm.allCases.filter { $0 != .none }
        let cell = CGSize(width: pillCanvas.width + 8, height: pillCanvas.height + 4)
        let sheet = CGSize(
            width: cell.width * CGFloat(materials.count) + 16,
            height: cell.height * 2 + pendantCanvas.height + 44
        )
        return Draw.image(size: sheet, scale: scale) { context in
            let dayRect = CGRect(x: 0, y: 0, width: sheet.width, height: cell.height + 8)
            context.setFillColor(PaperTone.cream.day.cgColor())
            context.fill(dayRect)
            context.setFillColor(PaperTone.cream.dim.cgColor())
            context.fill(CGRect(x: 0, y: dayRect.maxY, width: sheet.width, height: cell.height + 8))
            context.setFillColor(PaperTone.cream.day.cgColor())
            context.fill(CGRect(x: 0, y: dayRect.maxY + cell.height + 8, width: sheet.width, height: sheet.height))

            func place(_ image: CGImage?, at origin: CGPoint, size: CGSize) {
                guard let image else { return }
                // 画布已翻成 y 向下，贴图时翻回去
                context.saveGState()
                context.translateBy(x: origin.x, y: origin.y + size.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(image, in: CGRect(origin: .zero, size: size))
                context.restoreGState()
            }
            for (i, material) in materials.enumerated() {
                let x = 8 + CGFloat(i) * cell.width
                place(pill(material, night: false, scale: scale), at: CGPoint(x: x, y: 4), size: pillCanvas)
                place(pill(material, night: true, scale: scale), at: CGPoint(x: x, y: cell.height + 12), size: pillCanvas)
            }
            for (i, item) in charms.enumerated() {
                let origin = CGPoint(x: 40 + CGFloat(i) * 110, y: cell.height * 2 + 30)
                place(charm(item, scale: scale), at: origin, size: pendantCanvas)
            }
            place(rail(width: 300, night: false, scale: scale), at: CGPoint(x: 520, y: cell.height * 2 + 30),
                  size: CGSize(width: 300 + CarriageMetrics.pad * 2, height: CarriageMetrics.capHeightOnRail + CarriageMetrics.pad * 2))
            place(tbar(night: false, scale: scale), at: CGPoint(x: 880, y: cell.height * 2 + 40), size: tbarCanvas)
        }
    }
    #endif
}
