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
    /// 打字点在横梁中线左边多远。打字点对着插入位置（字与字之间），横梁大半盖在下一个字上。
    static let dotOffset: CGFloat = 7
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

/// 滑轨一端的滚轮：外层带投影，里层裁成圆角；滚花在里面上下循环移动，明暗盖在上面不动。
private final class KnobLayers {
    let container = CALayer()
    let clip = CALayer()
    let knurl = CALayer()
    let shade = CALayer()

    init() {
        let size = HeadArt.knobSize
        container.bounds = CGRect(origin: .zero, size: size)
        container.shadowColor = CGColor(gray: 0, alpha: 1)
        container.shadowOpacity = 0.55
        container.shadowRadius = 5
        container.shadowOffset = .zero
        container.shadowPath = CGPath(
            roundedRect: container.bounds, cornerWidth: 3, cornerHeight: 3, transform: nil
        )
        clip.frame = container.bounds
        clip.cornerRadius = 3
        clip.masksToBounds = true
        knurl.frame = CGRect(x: 0, y: 0, width: size.width, height: size.height + HeadArt.knobPeriod * 2)
        shade.frame = container.bounds
        clip.addSublayer(knurl)
        clip.addSublayer(shade)
        container.addSublayer(clip)
        let still: [String: CAAction] = ["position": NSNull(), "bounds": NSNull(), "contents": NSNull()]
        for layer in [container, clip, knurl, shade] { layer.actions = still }
    }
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
    private let pendantLayer = CALayer()
    private let bailLayer = CALayer()
    private let knobs = [KnobLayers(), KnobLayers()]

    // 吊坠的摆动：一个带阻尼的单摆，滚纸、打字、回车都会推它一下
    private var swingAngle: CGFloat = 0
    private var swingVelocity: CGFloat = 0
    private var swingLink: CADisplayLink?
    private var lastScroll: CGFloat?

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

        let tbarSize = HeadArt.tbarCanvas
        tbar.frame = CGRect(
            x: (size.width - tbarSize.width) / 2, y: m.pad - HeadArt.tbarTop,
            width: tbarSize.width, height: tbarSize.height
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

        // 套环套在滑轨上不动；吊坠扣在套环底下，绕着扣住的那一点摆
        bailLayer.bounds = CGRect(origin: .zero, size: HeadArt.bailCanvas)
        bailLayer.anchorPoint = CGPoint(x: 0.5, y: HeadArt.bailRailY / HeadArt.bailCanvas.height)
        pendantLayer.bounds = CGRect(origin: .zero, size: HeadArt.pendantCanvas)
        pendantLayer.anchorPoint = CGPoint(
            x: HeadArt.pendantLink.x / HeadArt.pendantCanvas.width,
            y: HeadArt.pendantLink.y / HeadArt.pendantCanvas.height
        )

        root.addSublayer(rail)
        for knob in knobs { root.addSublayer(knob.container) }
        root.addSublayer(pendantLayer)
        root.addSublayer(bailLayer)
        root.addSublayer(head)
        let still: [String: CAAction] = [
            "position": NSNull(), "bounds": NSNull(), "contents": NSNull(), "transform": NSNull(),
        ]
        rail.actions = still
        pendantLayer.actions = still
        bailLayer.actions = still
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopSwing() }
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
        // 滑轨图的高度随素材而定（实物图的卡箍可能更高），按图的实际高度居中在滑轨中心线上
        let railImageHeight = (rail.contents as! CGImage?).map { CGFloat($0.height) / max(rail.contentsScale, 1) }
            ?? m.capHeightOnRail + m.pad * 2
        rail.frame = CGRect(
            x: minX - m.pad, y: anchorY + m.railCenter - railImageHeight / 2,
            width: railRange.upperBound - minX + m.pad * 2, height: railImageHeight
        )
        head.position = headOrigin()
        let railY = anchorY + m.railCenter
        knobs[0].container.position = CGPoint(x: minX + HeadArt.knobSize.width / 2, y: railY)
        knobs[1].container.position = CGPoint(x: railRange.upperBound - HeadArt.knobSize.width / 2, y: railY)
        bailLayer.position = CGPoint(x: charmX, y: railY)
        pendantLayer.position = CGPoint(x: charmX, y: railY - HeadArt.bailRailY + HeadArt.bailLinkY)
        CATransaction.commit()
    }

    /// 纸滚到了哪里。两端的滚轮跟着转，吊坠被带得晃起来。
    func setScroll(_ offset: CGFloat) {
        let delta = offset - (lastScroll ?? offset)
        lastScroll = offset
        let period = HeadArt.knobPeriod
        var shift = (offset * 0.5).truncatingRemainder(dividingBy: period)
        if shift < 0 { shift += period }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for knob in knobs {
            // 纸往上走，滚轮朝人的这一面也往上走
            knob.knurl.frame.origin.y = -shift
        }
        CATransaction.commit()
        // 换章节时会一下子跳很远，那不算滚动
        if abs(delta) > 0.01, abs(delta) < 240 { nudgeCharm(delta * 0.045) }
    }

    /// 换材质、挂饰，或者切换白天 / 黑夜。
    func setStyle(material: HeadMaterial, charm: Charm, isNight: Bool) {
        self.material = material
        self.charm = charm
        self.isNight = isNight
        renderIfNeeded()
    }

    /// 推吊坠一下（给它一个角速度，弧度每秒）。之后它自己按单摆晃，慢慢停下来。
    func nudgeCharm(_ impulse: CGFloat) {
        guard charm != .none, window != nil else { return }
        swingVelocity = min(max(swingVelocity + impulse, -3.6), 3.6)
        if swingLink == nil {
            let link = displayLink(target: self, selector: #selector(stepSwing(_:)))
            link.add(to: .main, forMode: .common)
            swingLink = link
        }
    }

    @objc private func stepSwing(_ link: CADisplayLink) {
        let dt = CGFloat(min(max(link.targetTimestamp - link.timestamp, 1.0 / 240), 1.0 / 30))
        // 固有频率约 1.3 Hz，阻尼让它晃四五下停住
        swingVelocity += (-66 * swingAngle - 1.5 * swingVelocity) * dt
        swingAngle = min(max(swingAngle + swingVelocity * dt, -0.6), 0.6)
        if abs(swingAngle) < 0.002, abs(swingVelocity) < 0.02 {
            swingAngle = 0
            stopSwing()
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pendantLayer.setAffineTransform(CGAffineTransform(rotationAngle: swingAngle))
        CATransaction.commit()
    }

    private func stopSwing() {
        swingVelocity = 0
        swingLink?.invalidate()
        swingLink = nil
    }

    /// 把灯头移到光标的横坐标。`duration` 为 0 时不做动画。
    /// - Parameter delay: 先等这么久再动。打字时要等打字头击打完、落回去，才横移到下一格。
    func setHead(x: CGFloat, duration: CFTimeInterval, delay: CFTimeInterval = 0) {
        let from = head.presentation()?.position ?? head.position
        headX = x
        let to = headOrigin()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        head.position = to
        CATransaction.commit()
        head.removeAnimation(forKey: "move")
        guard duration > 0 else { return }
        let move = CABasicAnimation(keyPath: "position")
        move.fromValue = NSValue(point: from)
        move.toValue = NSValue(point: to)
        move.duration = duration
        move.beginTime = head.convertTime(CACurrentMediaTime(), from: nil) + delay
        move.fillMode = .backwards
        move.timingFunction = CAMediaTimingFunction(name: .easeOut)
        head.add(move, forKey: "move")
    }

    func setLEDs(_ newState: LEDState) {
        guard newState != state else { return }
        state = newState
        applyLEDs(animated: true)
    }

    /// 敲键时导字板轻轻弹一下。
    /// 击打用的时间：抬起、停一下、落回。横移要等到开始回落之后。
    static let strikeDuration: CFTimeInterval = 0.17
    static let strikeHold: CFTimeInterval = 0.075

    /// 敲一个字：打字头整根向上顶到字位上，盖住那个字，再落回来。
    /// - Parameter travel: 向上的行程，要够到字的中心。
    func strike(travel: CGFloat) {
        let hit = CAKeyframeAnimation(keyPath: "transform.translation.y")
        hit.values = [0, -travel, -travel, 0]
        hit.keyTimes = [0, 0.26, 0.42, 1]
        hit.timingFunctions = [
            CAMediaTimingFunction(name: .easeOut),
            CAMediaTimingFunction(name: .linear),
            CAMediaTimingFunction(controlPoints: 0.3, 0, 0.5, 1),
        ]
        hit.duration = Self.strikeDuration
        tbar.add(hit, forKey: "strike")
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
        if scale != old.scale || next.charm != old.charm || next.isNight != old.isNight {
            pendantLayer.contents = HeadArt.charm(next.charm, night: next.isNight, scale: scale)
            pendantLayer.contentsScale = scale
        }
        if scale != old.scale || next.isNight != old.isNight {
            bailLayer.contents = HeadArt.bail(night: next.isNight, scale: scale)
            bailLayer.contentsScale = scale
            let knurl = HeadArt.knobKnurl(night: next.isNight, scale: scale)
            let shade = HeadArt.knobShade(night: next.isNight, scale: scale)
            for knob in knobs {
                knob.knurl.contents = knurl
                knob.knurl.contentsScale = scale
                knob.shade.contents = shade
                knob.shade.contentsScale = scale
            }
        }
        pendantLayer.isHidden = next.charm == .none
        bailLayer.isHidden = next.charm == .none
        CATransaction.commit()
    }
}
