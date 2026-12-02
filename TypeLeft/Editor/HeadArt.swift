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
        }
    }

    /// 这种材质的实物贴图，已经裁成胶囊形。没有就返回 nil。
    static func photo(_ material: HeadMaterial) -> CGImage? {
        guard let url = Bundle.main.url(forResource: "head_\(material.rawValue)", withExtension: "png"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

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
            // 上沿一道高光、下沿一道暗边，显出厚度
            context.addPath(CGPath(
                roundedRect: rect.insetBy(dx: 0.75, dy: 0.75),
                cornerWidth: radius, cornerHeight: radius, transform: nil
            ))
            context.setLineWidth(1.5)
            context.replacePathWithStrokedPath()
            context.clip()
            Draw.verticalGradient(context, in: rect, stops: [
                (0, Draw.gray(1, 0.18)), (0.45, Draw.gray(1, 0.02)), (1, Draw.gray(0, 0.35)),
            ])
            context.restoreGState()

            if night, photo != nil || look.nightDim > 0 {
                context.saveGState()
                context.addPath(path)
                context.clip()
                let dim = photo != nil ? max(look.nightDim, 0.48) : look.nightDim
                context.setFillColor(CGColor(srgbRed: 0.05, green: 0.045, blue: 0.04, alpha: dim))
                context.fill(rect)
                context.restoreGState()
            }

            // 指示灯的槽
            for i in 0..<3 {
                let center = CGPoint(x: m.pad + 26 + CGFloat(i) * 19, y: m.pad + m.pillHeight / 2)
                context.setFillColor(Draw.gray(0, material == .ink ? 0.4 : 0.55))
                context.fillEllipse(in: CGRect(x: center.x - 6, y: center.y - 6, width: 12, height: 12))
            }
        }
    }

    // MARK: 花纹

    private static func drawPattern(_ material: HeadMaterial, in rect: CGRect, context: CGContext) {
        switch material {
        case .ink, .moonwhite:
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

    static var tbarCanvas: CGSize {
        CGSize(width: CarriageMetrics.capWidth + 8, height: CarriageMetrics.tHeight + 8)
    }

    /// T 形导字板：黑夜里是一道黑影，白天是磨砂的钢色。
    static func tbar(night: Bool, scale: CGFloat) -> CGImage? {
        let m = CarriageMetrics.self
        let size = tbarCanvas
        return Draw.image(size: size, scale: scale) { context in
            let cap = CGRect(x: 4, y: 2, width: m.capWidth, height: m.capHeight)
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

    static func rail(width: CGFloat, night: Bool, scale: CGFloat) -> CGImage? {
        let m = CarriageMetrics.self
        let size = CGSize(width: width + m.pad * 2, height: m.capHeightOnRail + m.pad * 2)
        let bar: [CGFloat] = night ? [0.21, 0.13, 0.055, 0.025] : [0.62, 0.44, 0.25, 0.13]
        let clamp: [CGFloat] = night ? [0.16, 0.08, 0.03] : [0.36, 0.2, 0.09]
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
            context.setFillColor(Draw.gray(bar[2]))
            context.fill(rect)
            context.restoreGState()

            // 圆杆：上亮下暗
            context.saveGState()
            context.clip(to: rect)
            Draw.verticalGradient(context, in: rect, stops: [
                (0, Draw.gray(bar[0])), (0.18, Draw.gray(bar[1])), (0.55, Draw.gray(bar[2])), (1, Draw.gray(bar[3])),
            ])
            context.setFillColor(Draw.gray(1, night ? 0.07 : 0.3))
            context.fill(CGRect(x: rect.minX, y: rect.minY + 1, width: rect.width, height: 1))
            context.restoreGState()

            // 两端的卡箍
            for x in [rect.minX, rect.maxX - 15] {
                let cap = CGRect(
                    x: x, y: size.height / 2 - m.capHeightOnRail / 2, width: 15, height: m.capHeightOnRail
                )
                context.saveGState()
                context.addPath(CGPath(roundedRect: cap, cornerWidth: 3, cornerHeight: 3, transform: nil))
                context.clip()
                Draw.verticalGradient(context, in: cap, stops: [
                    (0, Draw.gray(clamp[0])), (0.3, Draw.gray(clamp[1])), (1, Draw.gray(clamp[2])),
                ])
                context.setFillColor(Draw.gray(1, night ? 0.06 : 0.22))
                context.fill(CGRect(x: cap.minX, y: cap.minY + 1, width: cap.width, height: 1))
                context.restoreGState()
            }
        }
    }

    // MARK: 挂饰

    /// 挂饰的画布。挂点在顶边中点往下 14 的位置，正好是滑轨的中心线。
    static let charmCanvas = CGSize(width: 56, height: 128)
    static let charmHangOffset: CGFloat = 14

    static func charm(_ charm: Charm, scale: CGFloat) -> CGImage? {
        guard charm != .none else { return nil }
        let size = charmCanvas
        let brass = RGB(204, 168, 96)
        let centerX = size.width / 2
        return Draw.image(size: size, scale: scale) { context in
            context.setShadow(
                offset: CGSize(width: 0, height: -2 * scale), blur: 3.5 * scale,
                color: CGColor(gray: 0, alpha: 0.38)
            )
            // 套在滑轨上的环
            context.setStrokeColor(brass.cgColor())
            context.setLineWidth(2.2)
            context.strokeEllipse(in: CGRect(x: centerX - 5.5, y: 1.5, width: 11, height: 25))

            switch charm {
            case .none:
                break
            case .tassel:
                drawTassel(context, centerX: centerX)
            case .bell:
                drawChain(context, centerX: centerX, from: 26, color: brass)
                drawBell(context, centerX: centerX)
            case .ginkgo:
                drawChain(context, centerX: centerX, from: 26, color: brass)
                drawGinkgo(context, centerX: centerX)
            case .moon:
                drawChain(context, centerX: centerX, from: 26, color: brass)
                drawMoon(context, centerX: centerX)
            }
        }
    }

    /// 三节小链环。
    private static func drawChain(_ context: CGContext, centerX: CGFloat, from y: CGFloat, color: RGB) {
        context.setStrokeColor(color.cgColor())
        context.setLineWidth(1.3)
        context.strokeEllipse(in: CGRect(x: centerX - 2, y: y, width: 4, height: 8))
        context.strokeEllipse(in: CGRect(x: centerX - 3.2, y: y + 6.5, width: 6.4, height: 4.2))
        context.strokeEllipse(in: CGRect(x: centerX - 2, y: y + 9.5, width: 4, height: 8))
    }

    private static func drawTassel(_ context: CGContext, centerX: CGFloat) {
        let red = RGB(200, 46, 38)
        let deep = RGB(140, 24, 22)
        // 红绳
        context.setStrokeColor(red.cgColor())
        context.setLineWidth(1.6)
        context.move(to: CGPoint(x: centerX, y: 26))
        context.addLine(to: CGPoint(x: centerX, y: 44))
        context.strokePath()
        // 一个菱形的结
        let knot = CGMutablePath()
        knot.move(to: CGPoint(x: centerX, y: 42))
        knot.addLine(to: CGPoint(x: centerX + 9, y: 51))
        knot.addLine(to: CGPoint(x: centerX, y: 60))
        knot.addLine(to: CGPoint(x: centerX - 9, y: 51))
        knot.closeSubpath()
        context.addPath(knot)
        context.setFillColor(red.cgColor())
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.setStrokeColor(deep.cgColor(alpha: 0.75))
        context.setLineWidth(0.8)
        for offset in [-3.0, 0.0, 3.0] as [CGFloat] {
            context.move(to: CGPoint(x: centerX - 4.5 + offset, y: 46.5 - offset))
            context.addLine(to: CGPoint(x: centerX + 4.5 + offset, y: 55.5 - offset))
            context.move(to: CGPoint(x: centerX + 4.5 - offset, y: 46.5 - offset))
            context.addLine(to: CGPoint(x: centerX - 4.5 - offset, y: 55.5 - offset))
        }
        context.strokePath()
        // 金箍
        context.setFillColor(RGB(214, 178, 104).cgColor())
        context.fill(CGRect(x: centerX - 4.5, y: 61, width: 9, height: 5))
        context.setFillColor(Draw.gray(1, 0.4))
        context.fill(CGRect(x: centerX - 4.5, y: 61.6, width: 9, height: 0.8))
        // 穗子
        for i in 0..<13 {
            let t = CGFloat(i) / 12
            context.move(to: CGPoint(x: centerX - 4 + t * 8, y: 66))
            context.addLine(to: CGPoint(x: centerX - 8.5 + t * 17, y: 116))
            context.setStrokeColor((i.isMultiple(of: 2) ? red : deep).cgColor())
            context.setLineWidth(1.5)
            context.strokePath()
        }
    }

    private static func drawBell(_ context: CGContext, centerX: CGFloat) {
        let body = CGRect(x: centerX - 12.5, y: 48, width: 25, height: 25)
        context.setFillColor(RGB(206, 166, 84).cgColor())
        context.fill(CGRect(x: centerX - 3, y: 44, width: 6, height: 6))
        context.fillEllipse(in: body)
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.saveGState()
        context.addEllipse(in: body)
        context.clip()
        Draw.verticalGradient(context, in: body, stops: [
            (0, RGB(244, 218, 150).cgColor()), (0.5, RGB(204, 164, 84).cgColor()), (1, RGB(128, 94, 38).cgColor()),
        ])
        context.setFillColor(Draw.gray(1, 0.5))
        context.fillEllipse(in: CGRect(x: centerX - 8, y: 51, width: 8, height: 5))
        context.restoreGState()
        // 开口
        context.setFillColor(RGB(58, 40, 14).cgColor())
        context.fill(CGRect(x: centerX - 8.5, y: 64.2, width: 17, height: 1.6))
        context.fillEllipse(in: CGRect(x: centerX - 2.4, y: 62.6, width: 4.8, height: 4.8))
    }

    private static func drawGinkgo(_ context: CGContext, centerX: CGFloat) {
        let origin = CGPoint(x: centerX, y: 58)
        let radius: CGFloat = 30
        // 叶柄
        context.setStrokeColor(RGB(168, 126, 44).cgColor())
        context.setLineWidth(1.5)
        context.move(to: CGPoint(x: centerX, y: 43))
        context.addLine(to: origin)
        context.strokePath()
        // 扇形的叶片，中间一个小缺口。角度从 x 轴起算，画布 y 向下，所以 90° 是正下方
        func onArc(_ degrees: CGFloat, _ scale: CGFloat = 1) -> CGPoint {
            let a = degrees * .pi / 180
            return CGPoint(x: origin.x + cos(a) * radius * scale, y: origin.y + sin(a) * radius * scale)
        }
        let leaf = CGMutablePath()
        leaf.move(to: origin)
        leaf.addLine(to: onArc(38))
        for degrees in stride(from: 38.0, through: 85.0, by: 4.7) as StrideThrough<CGFloat> {
            leaf.addLine(to: onArc(degrees, 1 + 0.03 * sin(degrees * 0.9)))
        }
        leaf.addLine(to: onArc(90, 0.74))
        for degrees in stride(from: 95.0, through: 142.0, by: 4.7) as StrideThrough<CGFloat> {
            leaf.addLine(to: onArc(degrees, 1 + 0.03 * sin(degrees * 0.9)))
        }
        leaf.closeSubpath()
        context.addPath(leaf)
        context.setFillColor(RGB(232, 186, 62).cgColor())
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.saveGState()
        context.addPath(leaf)
        context.clip()
        Draw.verticalGradient(context, in: CGRect(x: 0, y: origin.y, width: charmCanvas.width, height: radius), stops: [
            (0, RGB(206, 158, 44).cgColor()), (1, RGB(244, 206, 88).cgColor()),
        ])
        context.setStrokeColor(RGB(150, 104, 24).cgColor(alpha: 0.5))
        context.setLineWidth(0.5)
        for degrees in stride(from: 44.0, through: 136.0, by: 7.6) as StrideThrough<CGFloat> {
            context.move(to: origin)
            context.addLine(to: onArc(degrees))
        }
        context.strokePath()
        context.restoreGState()
    }

    private static func drawMoon(_ context: CGContext, centerX: CGFloat) {
        let outer = CGPath(ellipseIn: CGRect(x: centerX - 14, y: 46, width: 28, height: 28), transform: nil)
        let bite = CGPath(ellipseIn: CGRect(x: centerX - 5.5, y: 42, width: 25, height: 25), transform: nil)
        let crescent = outer.subtracting(bite)
        context.addPath(crescent)
        context.setFillColor(RGB(240, 222, 156).cgColor())
        context.fillPath()
        context.setShadow(offset: .zero, blur: 0, color: nil)
        context.saveGState()
        context.addPath(crescent)
        context.clip()
        Draw.verticalGradient(context, in: CGRect(x: centerX - 14, y: 46, width: 28, height: 28), stops: [
            (0, RGB(250, 238, 190).cgColor()), (1, RGB(214, 184, 104).cgColor()),
        ])
        context.restoreGState()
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
            height: cell.height * 2 + charmCanvas.height + 44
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
                place(charm(item, scale: scale), at: origin, size: charmCanvas)
            }
            place(rail(width: 300, night: false, scale: scale), at: CGPoint(x: 520, y: cell.height * 2 + 30),
                  size: CGSize(width: 300 + CarriageMetrics.pad * 2, height: CarriageMetrics.capHeightOnRail + CarriageMetrics.pad * 2))
            place(tbar(night: false, scale: scale), at: CGPoint(x: 880, y: cell.height * 2 + 40), size: tbarCanvas)
        }
    }
    #endif
}
