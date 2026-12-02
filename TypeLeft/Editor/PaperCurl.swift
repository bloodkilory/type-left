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
/// 系统自带的位移滤镜方向又不可控，所以改成下面这种不靠滤镜的办法。）
///
/// 画面上每一行（一个点高）是一条，取没弯之前纸上对应的那一条：越往上取得越厚（压得越扁），也略微收窄，
/// 拼起来就是贴在圆柱上的样子。每一条叠三层：
/// - 纸：跟着正文走（颗粒、纸的上沿都随滚动），
/// - 光：钉在窗口上（台灯的光斑、顶上那段暗），
/// - 字：跟着正文走。
/// 纸和字都是比需要的范围多画了上下一段的缓存图，滚动时只改每一条取图的位置，不用重画。
/// 这些改动故意不包在自己的 CATransaction 里：那样会立刻提交，比下面正文的滚动早一帧上屏，
/// 交接处就会错开。跟着这一轮的隐式事务一起提交，才和正文同一帧。各层的隐式动画已经关掉了。
final class CurlView: NSView {
    private struct Row {
        /// 这一行取的是弯曲区顶上往下 top 到 bottom 这一条（没弯之前的纸上，点）。
        var top: CGFloat
        var bottom: CGFloat
        var paper: CALayer
        var light: CALayer
        var text: CALayer
    }

    private let root = CALayer()
    private var rows: [Row] = []
    private var builtFor: CurlGeometry?
    private var builtWidth: CGFloat = 0

    /// 没弯之前，弯曲区那一段纸有多高。
    private(set) var sourceHeight: CGFloat = 1
    private var paperCache: (top: CGFloat, height: CGFloat) = (0, 1)
    /// 弯曲区顶上那一行在正文里的位置；纸取图用的位置（纸的颗粒是循环的，可以挪整数个周期）。
    private var regionTop: CGFloat = 0
    private var paperTop: CGFloat = 0
    /// 字直接借正文的图块：给一个正文坐标，返回盖住它的那一块图和这块的顶。
    var textSource: ((CGFloat) -> (image: CGImage?, top: CGFloat)?)?
    /// 正文那一栏在窗口里的横向范围，字的图块只有这么宽。
    private var textColumn: (x: CGFloat, width: CGFloat) = (0, 0)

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

    func configure(curl: CurlGeometry) {
        guard builtFor != curl || builtWidth != bounds.width else { return }
        builtFor = curl
        builtWidth = bounds.width
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        rows.forEach { $0.paper.superlayer?.removeFromSuperlayer() }
        rows = []
        // 取整：折弯线到弯曲区顶的距离是整点，缓存图的像素格子就和下面平的部分对齐，取样不会被抹软
        sourceHeight = (curl.radius * CurlGeometry.maxAngle).rounded(.up)
        func arc(_ up: CGFloat) -> CGFloat { curl.radius * asin(min(max(up, 0) / curl.radius, 1)) }
        let still: [String: CAAction] = [
            "contents": NSNull(), "contentsRect": NSNull(), "bounds": NSNull(), "position": NSNull(),
        ]
        for row in 0..<Int(curl.bendY.rounded(.up)) {
            let upTop = curl.bendY - CGFloat(row)
            let top = sourceHeight - min(arc(upTop), sourceHeight)
            let bottom = sourceHeight - arc(max(upTop - 1, 0))
            let angle = asin(min((upTop - 0.5) / curl.radius, 1))
            let scale = CurlGeometry.depthRatio / (CurlGeometry.depthRatio + 1 - cos(angle))
            let container = CALayer()
            // 每条正好一个点高、落在整点上，和下面平的部分严丝合缝
            container.frame = CGRect(
                x: curl.centerX - bounds.width * scale / 2, y: CGFloat(row), width: bounds.width * scale, height: 1
            )
            container.actions = still
            let layers = (0..<3).map { _ -> CALayer in
                let layer = CALayer()
                layer.frame = container.bounds
                layer.contentsGravity = .resize
                layer.minificationFilter = .linear
                layer.actions = still
                container.addSublayer(layer)
                return layer
            }
            root.addSublayer(container)
            rows.append(Row(top: top, bottom: bottom, paper: layers[0], light: layers[1], text: layers[2]))
        }
        for row in rows {
            row.light.contentsRect = CGRect(
                x: 0, y: row.top / sourceHeight, width: 1, height: (row.bottom - row.top) / sourceHeight
            )
        }
        layoutTextLayers()
        CATransaction.commit()
    }

    /// 纸的缓存图：正文坐标里从 `top` 开始、高 `height` 的一段。
    func setPaper(_ image: CGImage?, top: CGFloat, height: CGFloat) {
        paperCache = (top, height)
        for row in rows { row.paper.contents = image }
    }

    /// 正文那一栏的横向范围（窗口坐标）。
    func setTextColumn(x: CGFloat, width: CGFloat) {
        guard x != textColumn.x || width != textColumn.width else { return }
        textColumn = (x, width)
        layoutTextLayers()
    }

    private func layoutTextLayers() {
        guard bounds.width > 0 else { return }
        for row in rows {
            // 每一行整体是按窗口宽度缩放过的，正文那一栏在里面同比例缩放
            let scale = row.text.superlayer.map { $0.bounds.width / bounds.width } ?? 1
            row.text.frame = CGRect(x: textColumn.x * scale, y: 0, width: textColumn.width * scale, height: 1)
        }
    }

    /// 正文的图块变了（重画了、换了），把每一行的字重新对上。
    func updateText() {
        guard let textSource else { return }
        let tileHeight = FlatTextView.tileHeight
        for row in rows {
            let a = regionTop + row.top, b = regionTop + row.bottom
            guard let tile = textSource((a + b) / 2) else {
                row.text.contents = nil
                continue
            }
            row.text.contents = tile.image
            row.text.contentsRect = CGRect(
                x: 0, y: (a - tile.top) / tileHeight, width: 1, height: (b - a) / tileHeight
            )
        }
    }

    /// 光：弯曲区那一段（没弯之前）的光斑和暗，钉在窗口上。
    func setLight(_ image: CGImage?) {
        for row in rows { row.light.contents = image }
    }



    /// 弯曲区顶上那一行现在对着正文的哪里。滚动时只改取图的位置。
    /// - Parameter paperTop: 纸取图用的位置。纸的颗粒按周期循环，缓存外面的位置可以换成缓存里等价的位置，省得重画。
    func scroll(to top: CGFloat, paperTop: CGFloat) {
        regionTop = top
        self.paperTop = paperTop
        for row in rows {
            row.paper.contentsRect = CGRect(
                x: 0, y: (paperTop + row.top - paperCache.top) / paperCache.height,
                width: 1, height: (row.bottom - row.top) / paperCache.height
            )
        }
        updateText()
    }

    /// 纸的缓存里，能放下整个弯曲区的取图位置范围。
    var paperRange: ClosedRange<CGFloat> {
        paperCache.top...max(paperCache.top, paperCache.top + paperCache.height - sourceHeight)
    }
}
