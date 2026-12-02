import AppKit
import QuartzCore

struct LEDState: Equatable {
    /// 绿灯：改动都已写盘。
    var saved = true
    /// 橙灯：台灯开着。
    var lampOn = true
    /// 红灯：保存失败，平时不亮。
    var warning = false
}

/// 滑轨和灯头各部分的尺寸。纵向都以“当前行底边”为零点往下量。
nonisolated enum CarriageMetrics {
    static let capGap: CGFloat = 4          // 行底到 T 形导字板顶
    static let capWidth: CGFloat = 28
    static let capHeight: CGFloat = 7
    static let stemWidth: CGFloat = 7
    static let tHeight: CGFloat = 36        // T 顶到灯头顶
    static let pillWidth: CGFloat = 136
    static let pillHeight: CGFloat = 56
    static let railHeight: CGFloat = 20
    static let capHeightOnRail: CGFloat = 36
    static let pad: CGFloat = 18            // 留给投影的边

    static var pillTop: CGFloat { capGap + tHeight }
    static var railCenter: CGFloat { pillTop + pillHeight / 2 }
    /// 灯口：琥珀色灯条的位置。
    static var lampY: CGFloat { pillTop + 1 }
}

/// 文字上面的那一层：横贯的滑轨和跟着光标走的灯头。不接收鼠标。
final class CarriageView: NSView {
    private let root = CALayer()
    private let rail = CALayer()
    private let head = CALayer()
    private let tbar = CALayer()
    private let pill = CALayer()
    private let strip = CALayer()
    private let leds = [CALayer(), CALayer(), CALayer()]
    private let charmLayer = CALayer()

    private var railRange: ClosedRange<CGFloat> = 0...0
    private var anchorY: CGFloat = 0
    private var headX: CGFloat = 0
    private var charmX: CGFloat = 0
    private var state = LEDState()

    private var material = HeadMaterial.ink
    private var charm = Charm.none
    private var isNight = true

    /// 上一次渲染用的条件；有变化才重画对应的图。
    private struct Rendered: Equatable {
        var scale: CGFloat = 0
        var railWidth: CGFloat = 0
        var material = HeadMaterial.ink
        var charm = Charm.none
        var isNight = true
    }
    private var rendered = Rendered()

    private static var headSize: CGSize {
        CGSize(
            width: CarriageMetrics.pillWidth + CarriageMetrics.pad * 2,
            height: CarriageMetrics.tHeight + CarriageMetrics.pillHeight + CarriageMetrics.pad * 2
        )
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer = root
        wantsLayer = true
        root.isGeometryFlipped = true

        let m = CarriageMetrics.self
        let size = Self.headSize
        head.bounds = CGRect(origin: .zero, size: size)
        head.anchorPoint = .zero

        tbar.frame = CGRect(
            x: (size.width - m.capWidth) / 2 - 4, y: m.pad - 2,
            width: m.capWidth + 8, height: m.tHeight + 8
        )
        pill.frame = CGRect(
            x: 0, y: m.tHeight, width: size.width, height: m.pillHeight + m.pad * 2
        )
        strip.frame = CGRect(x: size.width / 2 - 15, y: m.pad + m.tHeight - 1.5, width: 30, height: 3)
        strip.cornerRadius = 1.5
        strip.shadowOffset = .zero
        strip.shadowRadius = 5

        head.addSublayer(tbar)
        head.addSublayer(pill)
        head.addSublayer(strip)
        for (i, led) in leds.enumerated() {
            let radius: CGFloat = 4.5
            let center = CGPoint(
                x: m.pad + 26 + CGFloat(i) * 19,
                y: m.pad + m.tHeight + m.pillHeight / 2
            )
            led.frame = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
            led.cornerRadius = radius
            led.borderWidth = 1
            led.shadowOffset = .zero
            led.shadowRadius = 3.5
            head.addSublayer(led)
        }

        // 挂饰的挂点在图的顶边中点，摆动绕着它转
        charmLayer.bounds = CGRect(origin: .zero, size: HeadArt.charmCanvas)
        charmLayer.anchorPoint = CGPoint(x: 0.5, y: HeadArt.charmHangOffset / HeadArt.charmCanvas.height)

        root.addSublayer(rail)
        root.addSublayer(charmLayer)
        root.addSublayer(head)
        let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        rail.actions = still
        charmLayer.actions = still
        tbar.actions = ["contents": NSNull()]
        pill.actions = ["contents": NSNull()]
        applyLEDs(animated: false)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        renderIfNeeded()
    }

    // MARK: 对外

    /// - Parameter charmX: 挂饰挂在滑轨上的横坐标。
    func layoutRail(minX: CGFloat, maxX: CGFloat, anchorY: CGFloat, charmX: CGFloat) {
        railRange = minX...max(minX, maxX)
        self.anchorY = anchorY
        self.charmX = charmX
        renderIfNeeded()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let m = CarriageMetrics.self
        rail.frame = CGRect(
            x: minX - m.pad, y: anchorY + m.railCenter - m.capHeightOnRail / 2 - m.pad,
            width: railRange.upperBound - minX + m.pad * 2, height: m.capHeightOnRail + m.pad * 2
        )
        head.position = headOrigin()
        charmLayer.position = CGPoint(x: charmX, y: anchorY + m.railCenter)
        CATransaction.commit()
    }

    /// 换材质、挂饰，或者切换白天 / 黑夜。
    func setStyle(material: HeadMaterial, charm: Charm, isNight: Bool) {
        self.material = material
        self.charm = charm
        self.isNight = isNight
        renderIfNeeded()
    }

    /// 回车时挂饰晃几下。
    func swingCharm() {
        guard charm != .none else { return }
        let swing = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        swing.values = [0, 0.16, -0.11, 0.07, -0.04, 0.02, 0]
        swing.keyTimes = [0, 0.14, 0.34, 0.52, 0.7, 0.86, 1]
        swing.duration = 1.5
        swing.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: 6)
        charmLayer.add(swing, forKey: "swing")
    }

    /// 把灯头移到光标的横坐标。`duration` 为 0 时不做动画。
    func setHead(x: CGFloat, duration: CFTimeInterval) {
        headX = x
        CATransaction.begin()
        if duration > 0 {
            CATransaction.setAnimationDuration(duration)
            CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeOut))
        } else {
            CATransaction.setDisableActions(true)
        }
        head.position = headOrigin()
        CATransaction.commit()
    }

    func setLEDs(_ newState: LEDState) {
        guard newState != state else { return }
        state = newState
        applyLEDs(animated: true)
    }

    /// 敲键时导字板轻轻弹一下。
    func strike() {
        let bump = CABasicAnimation(keyPath: "transform.translation.y")
        bump.fromValue = -2.5
        bump.toValue = 0
        bump.duration = 0.1
        bump.timingFunction = CAMediaTimingFunction(name: .easeOut)
        tbar.add(bump, forKey: "strike")
    }

    // MARK: 内部

    private func headOrigin() -> CGPoint {
        CGPoint(
            x: headX - Self.headSize.width / 2,
            y: anchorY + CarriageMetrics.capGap - CarriageMetrics.pad
        )
    }

    private func applyLEDs(animated: Bool) {
        CATransaction.begin()
        if animated {
            CATransaction.setAnimationDuration(0.25)
        } else {
            CATransaction.setDisableActions(true)
        }
        let specs: [(lit: Bool, on: RGB, off: RGB)] = [
            (state.saved, RGB(86, 214, 110), RGB(44, 70, 50)),
            (state.lampOn, RGB(247, 147, 58), RGB(84, 60, 40)),
            (state.warning, RGB(232, 88, 74), RGB(78, 52, 50)),
        ]
        for (led, spec) in zip(leds, specs) {
            let color = spec.lit ? spec.on : spec.off
            led.backgroundColor = color.cgColor()
            led.borderColor = spec.lit
                ? color.mixed(with: RGB(255, 255, 255), 0.55).cgColor()
                : CGColor(gray: 0, alpha: 0.35)
            led.shadowColor = color.cgColor()
            led.shadowOpacity = spec.lit ? 0.9 : 0
        }
        let amber = state.lampOn ? Theme.amberRGB : RGB(112, 80, 36)
        strip.backgroundColor = amber.cgColor()
        strip.shadowColor = amber.cgColor()
        strip.shadowOpacity = state.lampOn ? 1 : 0
        CATransaction.commit()
    }

    private func renderIfNeeded() {
        var next = Rendered()
        next.scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        next.railWidth = railRange.upperBound - railRange.lowerBound
        next.material = material
        next.charm = charm
        next.isNight = isNight
        guard next != rendered else { return }
        let old = rendered
        rendered = next
        let scale = next.scale

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if scale != old.scale || next.isNight != old.isNight {
            tbar.contents = HeadArt.tbar(night: next.isNight, scale: scale)
            tbar.contentsScale = scale
        }
        if scale != old.scale || next.isNight != old.isNight || next.material != old.material {
            pill.contents = HeadArt.pill(next.material, night: next.isNight, scale: scale)
            pill.contentsScale = scale
        }
        if (scale != old.scale || next.isNight != old.isNight || next.railWidth != old.railWidth), next.railWidth > 0 {
            rail.contents = HeadArt.rail(width: next.railWidth, night: next.isNight, scale: scale)
            rail.contentsScale = scale
        }
        if scale != old.scale || next.charm != old.charm {
            charmLayer.contents = HeadArt.charm(next.charm, scale: scale)
            charmLayer.contentsScale = scale
        }
        charmLayer.isHidden = next.charm == .none
        // 黑夜里挂饰不在灯光下，只剩一个暗影
        charmLayer.opacity = next.isNight ? 0.42 : 1
        CATransaction.commit()
    }
}
