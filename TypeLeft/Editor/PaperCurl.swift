import AppKit
import QuartzCore

/// 纸的上半截向后卷过去：像真打字机一样，纸绕着后面的滚筒弯上去。
///
/// 从折弯线往上，纸贴在一个半径为 `radius` 的圆柱上。越往上越朝后转，所以行与行越挤越密，
/// 纸也因为离得远而略微变窄。折弯线以下完全是平的，打字的那几行不受影响。
nonisolated struct CurlGeometry: Equatable, Sendable {
    /// 折弯线在画面里的位置（点，y 向下）。这条线以上开始弯。
    var bendY: CGFloat
    /// 圆柱的半径（点）。
    var radius: CGFloat
    /// 纸的横向中线，变窄是朝它收。
    var centerX: CGFloat

    /// 看到的最上沿转过去的角度。再大行就挤得认不出来了。
    static let maxAngle: CGFloat = 68 * .pi / 180
    /// 眼睛到纸面的距离，是半径的几倍。越小透视越强。
    static let depthRatio: CGFloat = 5

    /// 折弯线放在离顶边 `height` 的位置时，对应的圆柱。
    init(bendY: CGFloat, centerX: CGFloat) {
        self.bendY = bendY
        self.centerX = centerX
        radius = max(bendY, 0.001) / sin(Self.maxAngle)
    }

    /// 弯上去的那一段比它在画面上占的高度多出来多少：正文要往窗口顶边以外多排这么高，才够卷。
    var overhang: CGFloat { radius * Self.maxAngle - bendY }

    /// 画面上的一点，对应没弯之前纸上的哪一点。鼠标点在弯上去的地方时用它换算。
    func source(of point: CGPoint) -> CGPoint {
        let up = bendY - point.y
        guard up > 0 else { return point }
        let angle = asin(min(up / radius, 0.985))
        let scale = Self.depthRatio / (Self.depthRatio + 1 - cos(angle))
        return CGPoint(x: centerX + (point.x - centerX) / scale, y: bendY - radius * angle)
    }

    /// 离折弯线 `up` 高的地方转过去了多少（0 是正对着人，1 是转到看不见）。用来算明暗。
    func turn(at up: CGFloat) -> CGFloat {
        1 - cos(asin(min(max(up, 0) / radius, 0.985)))
    }
}

/// 装着纸和正文的那一层。弯曲的滤镜加在它上面，纸、灯光、字一起弯。
final class PaperHolderView: NSView {
    override var isFlipped: Bool { true }
}

/// 盖在弯上去那一段上面的明暗：越往后转越暗。不接收鼠标。
final class CurlShadeView: NSView {
    private let gradient = CAGradientLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer = gradient
        wantsLayer = true
        gradient.actions = ["bounds": NSNull(), "position": NSNull(), "colors": NSNull(), "locations": NSNull()]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// 视图从窗口顶边盖到折弯线。
    func update(curl: CurlGeometry, strength: CGFloat) {
        // 图层坐标 y 向上：0 是折弯线，1 是顶边
        let steps = 10
        var colors: [CGColor] = []
        var locations: [NSNumber] = []
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let turn = curl.turn(at: t * curl.bendY) / curl.turn(at: curl.bendY)
            colors.append(CGColor(srgbRed: 0.03, green: 0.028, blue: 0.025, alpha: strength * pow(turn, 0.85)))
            locations.append(NSNumber(value: Double(t)))
        }
        gradient.startPoint = CGPoint(x: 0.5, y: 0)
        gradient.endPoint = CGPoint(x: 0.5, y: 1)
        gradient.colors = colors
        gradient.locations = locations
    }
}

/// 弯上去的那一段画面。（试过给图层加自定义的 Core Image 滤镜来弯，整个窗口会变白；
/// 系统自带的位移滤镜方向又不可控，所以改成下面这种不靠滤镜的办法。）做法：把纸和正文那一层的上半截拍成一张图，再按行切开——
/// 画面上每一行（一个点高）取图里对应的那一条，越往上取得越厚（压得越扁）、也略微收窄，
/// 拼起来就是贴在圆柱上的样子。它盖在真正的正文上面，不接收鼠标；鼠标点下去的位置由
/// `CurlGeometry.source(of:)` 换算回去。
final class CurlView: NSView {
    private let root = CALayer()
    private var strips: [CALayer] = []
    private var builtFor: CurlGeometry?
    private var builtWidth: CGFloat = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer = root
        wantsLayer = true
        root.isGeometryFlipped = true
        root.masksToBounds = true
        root.backgroundColor = Theme.desk.cgColor()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// - Parameters:
    ///   - image: 没弯之前的画面，从卷到最上面的那一行一直到折弯线，和视图等宽。
    ///   - flipped: 这张图是不是上下颠倒着存的。
    func update(image: CGImage?, curl: CurlGeometry, flipped: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if builtFor != curl || builtWidth != bounds.width {
            rebuild(curl: curl, flipped: flipped)
        }
        for strip in strips { strip.contents = image }
        CATransaction.commit()
    }

    private func rebuild(curl: CurlGeometry, flipped: Bool) {
        builtFor = curl
        builtWidth = bounds.width
        strips.forEach { $0.removeFromSuperlayer() }
        strips = []
        let rows = Int(curl.bendY.rounded(.up))
        let sourceHeight = curl.radius * CurlGeometry.maxAngle
        // 纸上离折弯线多远（弧长）
        func arc(_ up: CGFloat) -> CGFloat { curl.radius * asin(min(max(up, 0) / curl.radius, 1)) }
        for row in 0..<rows {
            let upTop = curl.bendY - CGFloat(row)
            let upBottom = max(upTop - 1, 0)
            let top = min(arc(upTop), sourceHeight), bottom = arc(upBottom)
            let angle = asin(min((upTop - 0.5) / curl.radius, 1))
            let scale = CurlGeometry.depthRatio / (CurlGeometry.depthRatio + 1 - cos(angle))
            let strip = CALayer()
            let y = (sourceHeight - top) / sourceHeight
            let height = (top - bottom) / sourceHeight
            strip.contentsRect = CGRect(x: 0, y: flipped ? 1 - y - height : y, width: 1, height: height)
            // 每条多盖半个点，行与行之间不露缝
            strip.frame = CGRect(
                x: curl.centerX - bounds.width * scale / 2, y: CGFloat(row),
                width: bounds.width * scale, height: 1.5
            )
            strip.contentsGravity = .resize
            strip.minificationFilter = .trilinear
            strip.actions = ["contents": NSNull()]
            root.addSublayer(strip)
            strips.append(strip)
        }
    }
}
