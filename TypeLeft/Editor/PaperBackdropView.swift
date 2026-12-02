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
        let size = grainSize
        // 颗粒层比视口高出一格，按滚动量取模平移，看起来就是连续的一张纸
        let shift = scrollOffset.truncatingRemainder(dividingBy: size)
        grain.frame = CGRect(
            x: paperX, y: -size - shift,
            width: paperWidth, height: bounds.height + size * 3
        )

        let path = paperPath()
        paperMask.path = path
        paperShadow.path = path
        paperShadow.shadowPath = path
    }

    /// 纸的轮廓：上边两个圆角，下边一直伸出窗口。
    private func paperPath() -> CGPath {
        let radius = Self.cornerRadius
        let minX = paperX
        let maxX = paperX + paperWidth
        let bottom = bounds.height + radius
        let path = CGMutablePath()
        guard paperTop > -radius else {
            path.addRect(CGRect(x: minX, y: -radius, width: paperWidth, height: bottom + radius))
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
        let image = NSImage(cgImage: tile, size: NSSize(width: grainSize, height: grainSize))
        grain.contentsScale = scale
        grain.backgroundColor = NSColor(patternImage: image).cgColor
    }
}
