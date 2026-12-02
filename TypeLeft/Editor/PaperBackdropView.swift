import AppKit
import ImageIO
import QuartzCore

/// 文字下面的那一层：桌面、纸、灯光、纸的颗粒。
/// 纸的上沿和颗粒跟着正文滚动，灯光固定在灯头的位置。
final class PaperBackdropView: NSView {
    /// 纸是直角的，只留一点点圆，免得尖得发硬。
    static let cornerRadius: CGFloat = 5
    /// 纸面细节贴图平铺一格的边长（点）。有实物贴图时按贴图的尺寸来。
    private var grainSize: CGFloat = 220
    private static let glowBelow: CGFloat = 40

    private let root = CALayer()
    private let paperShadow = CAShapeLayer()
    private let paper = CALayer()
    private let paperMask = CAShapeLayer()
    private let base = CALayer()
    private let cone = CALayer()
    private let grain = CALayer()
    private let topFade = CALayer()

    private var paperX: CGFloat = 0
    private var paperWidth: CGFloat = 0
    private var paperTop: CGFloat = 0
    private var scrollOffset: CGFloat = 0
    private var lampOrigin = CGPoint.zero
    private var coneSpec: ConeSpec?
    private var grainScale: CGFloat = 0
    private var grainTile: CGImage?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer = root
        wantsLayer = true

        root.isGeometryFlipped = true
        root.masksToBounds = true
        root.backgroundColor = Theme.desk.cgColor()

        paperShadow.fillColor = Theme.desk.cgColor()
        paperShadow.shadowColor = CGColor(gray: 0, alpha: 1)
        paperShadow.shadowOpacity = 0.55
        paperShadow.shadowRadius = 18
        paperShadow.shadowOffset = .zero

        base.backgroundColor = PaperTone.cream.dim.cgColor()
        cone.contentsGravity = .resize
        cone.magnificationFilter = .linear
        topFade.contents = LightRenderer.topFade()
        topFade.contentsGravity = .resize
        paper.mask = paperMask
        paper.addSublayer(base)
        paper.addSublayer(cone)
        paper.addSublayer(topFade)
        paper.addSublayer(grain)

        root.addSublayer(paperShadow)
        root.addSublayer(paper)

        // 这些层的位置由滚动和布局直接决定，不要隐式动画；光斑的移动另行控制
        let still: [String: CAAction] = [
            "position": NSNull(), "bounds": NSNull(), "path": NSNull(),
            "contents": NSNull(), "hidden": NSNull(), "shadowPath": NSNull(),
        ]
        for layer in [paperShadow, paper, paperMask, base, grain, topFade] {
            layer.actions = still
        }
        cone.actions = ["contents": NSNull(), "hidden": NSNull()]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        refreshGrain()
    }

    override func layout() {
        super.layout()
        updatePaperGeometry()
    }

    // MARK: 对外

    /// 纸上卷那一段的光斑要不要重画：光斑的位置大小、开关、纸的左右范围，
    /// 以及纸的上沿（只在它卷进来的时候才算数）。
    struct LightKey: Equatable {
        var cone: CGRect
        var coneSpec: ConeSpec?
        var paperX: CGFloat
        var paperWidth: CGFloat
        var paperTop: CGFloat?
    }

    func lightKey(edgeMatters: Bool) -> LightKey {
        LightKey(
            cone: cone.isHidden ? .null : (cone.presentation()?.frame ?? cone.frame), coneSpec: cone.isHidden ? nil : coneSpec,
            paperX: paperX, paperWidth: paperWidth, paperTop: edgeMatters ? paperTop.rounded() : nil
        )
    }

    /// 纸上卷那一段的纸要不要重画：纸色、左右范围、颗粒。随滚动变的部分由缓存的余量负责。
    struct PaperKey: Equatable {
        var color: CGColor?
        var paperX: CGFloat
        var paperWidth: CGFloat
        var grainSize: CGFloat
        var hasGrain: Bool
    }

    var paperKey: PaperKey {
        PaperKey(
            color: base.backgroundColor, paperX: paperX, paperWidth: paperWidth,
            grainSize: grainSize, hasGrain: grainTile != nil
        )
    }

    /// 纸的颗粒竖向重复一次的距离（贴图是上下对称的两格）。
    var grainPeriod: CGFloat { grainTile == nil ? 0 : grainSize * 2 }

    /// 纸的上沿在本视图里的 y。
    var paperTopEdge: CGFloat { paperTop }

    func setPaper(x: CGFloat, width: CGFloat) {
        paperX = x
        paperWidth = width
        updatePaperGeometry()
    }

    /// - Parameters:
    ///   - paperTop: 纸上沿在本视图里的 y。
    ///   - offset: 正文的滚动量，颗粒跟着它走。
    func setScroll(paperTop: CGFloat, offset: CGFloat) {
        self.paperTop = paperTop
        scrollOffset = offset
        updateScrolling()
    }

    /// - Parameter isOn: 黑夜（暗纸加灯光）还是白天（整张纸均匀明亮）。
    func setLight(isOn: Bool, level: Int, spread: Double, reach: CGFloat, paper: PaperTone) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        base.backgroundColor = (isOn ? paper.dim : paper.day).cgColor()
        cone.isHidden = !isOn
        topFade.isHidden = !isOn
        let spec = ConeSpec(
            reach: max(reach.rounded(), 40), below: Self.glowBelow, spread: spread, level: level,
            lit: paper.lit, hot: paper.litHot
        )
        if spec != coneSpec {
            coneSpec = spec
            cone.contents = LightRenderer.cone(spec)
            cone.frame = coneFrame()
        }
        CATransaction.commit()
    }

    /// 把光斑移到灯口的位置。`duration` 为 0 时不做动画。
    func setLamp(origin: CGPoint, duration: CFTimeInterval, delay: CFTimeInterval = 0) {
        let from = cone.presentation()?.position ?? cone.position
        lampOrigin = origin
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cone.frame = coneFrame()
        CATransaction.commit()
        cone.removeAnimation(forKey: "move")
        guard duration > 0 else { return }
        // 和灯头同步：同样的时长、同样的延迟
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: from)
        move.toValue = NSValue(point: cone.position)
        move.duration = duration
        move.beginTime = cone.convertTime(CACurrentMediaTime(), from: nil) + delay
        move.fillMode = .backwards
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        cone.add(move, forKey: "move")
    }

    /// 不经过图层渲染，直接把纸画到 `context` 里（本视图的坐标，y 向下）：桌面、纸色、颗粒。
    /// 纸上卷的那一段要用；渲染整棵图层树太慢。
    func drawPaper(in context: CGContext) {
        context.setFillColor(Theme.desk.cgColor())
        context.fill(bounds.insetBy(dx: 0, dy: -4000))
        // 纸两侧落在桌面上的投影，和下面平的那块一样
        let scale = CGFloat(context.ctm.a).magnitude
        context.saveGState()
        context.setShadow(offset: .zero, blur: paperShadow.shadowRadius * 2 * scale, color: CGColor(gray: 0, alpha: CGFloat(paperShadow.shadowOpacity)))
        context.addPath(paperPath(extendingUp: 4000))
        context.setFillColor(Theme.desk.cgColor())
        context.fillPath()
        context.restoreGState()
        context.saveGState()
        context.addPath(paperPath(extendingUp: 4000))
        context.clip()
        if let color = base.backgroundColor {
            context.setFillColor(color)
            context.fill(CGRect(x: paperX, y: -4000, width: paperWidth, height: bounds.height + 8000))
        }
        if let tile = grainTile {
            // 颗粒按滚动量错开，和平的那部分接得上
            context.draw(tile, in: CGRect(x: paperX, y: grain.frame.minY, width: grainSize, height: grainSize * 2), byTiling: true)
        }
        context.restoreGState()
    }

    /// 光斑和纸顶上那段暗（本视图的坐标），只画在纸的左右范围里。
    func drawLight(in context: CGContext) {
        func draw(_ image: CGImage, in rect: CGRect) {
            context.saveGState()
            context.translateBy(x: rect.minX, y: rect.maxY)
            context.scaleBy(x: 1, y: -1)
            context.draw(image, in: CGRect(origin: .zero, size: rect.size))
            context.restoreGState()
        }
        context.saveGState()
        // 只照在纸上：纸的上沿卷进来的时候，上面的桌面不该被照亮
        context.addPath(paperPath(extendingUp: 4000))
        context.clip()
        context.interpolationQuality = .low
        if !cone.isHidden, let image = cone.contents.map({ $0 as! CGImage }) {
            // 光斑正在挪的时候，按此刻屏幕上的位置画，和下面平的那块对得上
            draw(image, in: cone.presentation()?.frame ?? cone.frame)
        }
        if !topFade.isHidden, let image = topFade.contents.map({ $0 as! CGImage }) {
            draw(image, in: topFade.frame)
        }
        context.restoreGState()
    }

    /// 光斑是不是正在挪（有动画）。
    var isLampMoving: Bool { cone.animation(forKey: "move") != nil }

    // MARK: 内部

    private func coneFrame() -> CGRect {
        let reach = coneSpec?.reach ?? 0
        return CGRect(
            x: lampOrigin.x - reach, y: lampOrigin.y - reach,
            width: reach * 2, height: reach + Self.glowBelow
        )
    }

    private func updatePaperGeometry() {
        paper.frame = bounds
        paperShadow.frame = bounds
        paperMask.frame = bounds
        base.frame = CGRect(x: paperX, y: 0, width: paperWidth, height: bounds.height)
        topFade.frame = CGRect(x: paperX, y: 0, width: paperWidth, height: bounds.height * 0.34)
        refreshGrain()
        updateScrolling()
    }

    private func updateScrolling() {
        // 颗粒贴图竖着是两格（上一格、下一格是它的倒影），按滚动量取模平移，看起来就是连续的一张纸。
        // 图层高度取整到整格，图案从上往下排还是从下往上排都一样，纸上卷那一段才拼得上。
        let period = grainSize * 2
        let shift = scrollOffset.truncatingRemainder(dividingBy: period)
        grain.frame = CGRect(
            x: paperX, y: -period - shift,
            width: paperWidth, height: ((bounds.height + period * 3) / period).rounded(.up) * period
        )

        let path = paperPath()
        paperMask.path = path
        paperShadow.path = path
        paperShadow.shadowPath = path
    }

    /// 纸的轮廓：上边两个圆角，下边一直伸出窗口。
    private func paperPath() -> CGPath { paperPath(extendingUp: 0) }

    /// 纸的轮廓。`extendingUp` 给纸上卷那一段用：纸的上沿还没到时，往上多伸出去这么多。
    private func paperPath(extendingUp extra: CGFloat) -> CGPath {
        let radius = Self.cornerRadius
        let minX = paperX
        let maxX = paperX + paperWidth
        let bottom = bounds.height + radius + extra
        let path = CGMutablePath()
        guard paperTop > -radius - extra else {
            path.addRect(CGRect(x: minX, y: -radius - extra, width: paperWidth, height: bottom + radius + extra))
            return path
        }
        path.move(to: CGPoint(x: minX, y: bottom))
        path.addLine(to: CGPoint(x: minX, y: paperTop + radius))
        path.addArc(
            tangent1End: CGPoint(x: minX, y: paperTop),
            tangent2End: CGPoint(x: minX + radius, y: paperTop), radius: radius
        )
        path.addLine(to: CGPoint(x: maxX - radius, y: paperTop))
        path.addArc(
            tangent1End: CGPoint(x: maxX, y: paperTop),
            tangent2End: CGPoint(x: maxX, y: paperTop + radius), radius: radius
        )
        path.addLine(to: CGPoint(x: maxX, y: bottom))
        path.closeSubpath()
        return path
    }

    private func refreshGrain() {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        guard scale != grainScale else { return }
        grainScale = scale
        // 优先用实物纸张的明暗细节（Tools/prepare_paper.swift 处理出来的），没有就用程序生成的噪点
        let tile: CGImage
        if let url = Bundle.main.url(forResource: "paper_grain", withExtension: "png"),
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let photo = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            tile = photo
            grainSize = CGFloat(photo.width) / 2
        } else if let generated = LightRenderer.grainTile(points: grainSize, scale: scale) {
            tile = generated
        } else {
            return
        }
        // 上下对称：下面接一份倒过来的。这样不管哪边画的时候把图翻没翻，看起来都一样
        let mirrored = Draw.image(size: CGSize(width: grainSize, height: grainSize * 2), scale: CGFloat(tile.width) / grainSize) { context in
            let size = grainSize
            context.draw(tile, in: CGRect(x: 0, y: 0, width: size, height: size))
            context.saveGState()
            context.translateBy(x: 0, y: size * 2)
            context.scaleBy(x: 1, y: -1)
            context.draw(tile, in: CGRect(x: 0, y: 0, width: size, height: size))
            context.restoreGState()
        } ?? tile
        grainTile = mirrored
        let image = NSImage(cgImage: mirrored, size: NSSize(width: grainSize, height: grainSize * 2))
        grain.contentsScale = scale
        grain.backgroundColor = NSColor(patternImage: image).cgColor
    }
}
