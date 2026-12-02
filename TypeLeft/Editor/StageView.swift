import AppKit
import QuartzCore

/// 整个打字机画面，自下而上三层：纸和灯光、正文、滑轨和灯头。
///
/// 打字机式滚动：光标所在的那一行始终停在滑轨上方的固定位置，
/// 写满一行，纸往上走一行；灯头横向跟着光标。
final class StageView: NSView, NSTextViewDelegate, NSLayoutManagerDelegate {
    private enum Metrics {
        static let maxPaperWidth: CGFloat = 820
        static let sideRoom: CGFloat = 110           // 纸两侧至少留给桌面的宽度
        static let paperTopMargin: CGFloat = 104     // 纸上沿到第一行顶
        static let titleOffset: CGFloat = 64         // 标题顶到第一行顶
        static let anchorRatio: CGFloat = 0.60       // 当前行底边在窗口高度上的位置
    }

    private struct Geometry: Equatable {
        var size = CGSize.zero
        var clipFrame = CGRect.zero
        var lineHeight: CGFloat = 0
        var paperX: CGFloat = 0
        var paperWidth: CGFloat = 0
        var textX: CGFloat = 0
        var textWidth: CGFloat = 0
        var anchorY: CGFloat = 0
        var topPad: CGFloat = 0
    }

    // MARK: 对外

    var onTextChange: ((String) -> Void)?
    var onKeySound: ((TypeSounds.Kind) -> Void)?
    var onPointerMove: (() -> Void)?

    var lamp = LampSettings() {
        didSet { if lamp != oldValue { applyLamp() } }
    }

    /// 灯头材质、挂饰、纸色（NSView 自己有个 appearance，所以换个名字）。
    var look = Appearance() {
        didSet { if look != oldValue { applyLamp() } }
    }

    var typography = Typography() {
        didSet { if typography != oldValue { applyTypography() } }
    }

    var leds = LEDState() {
        didSet { carriage.setLEDs(leds) }
    }

    var chapterTitle = "" {
        didSet { if chapterTitle != oldValue { titleLabel.stringValue = chapterTitle } }
    }

    /// 目录面板盖在上面时不接收键盘输入。
    var isCovered = false {
        didSet {
            guard isCovered != oldValue else { return }
            if isCovered {
                if window?.firstResponder === textView { window?.makeFirstResponder(nil) }
            } else {
                focusText()
            }
        }
    }

    // MARK: 子视图

    private let backdrop = PaperBackdropView()
    private let scrollView = StageScrollView()
    private let textView: PaperTextView
    private let carriage = CarriageView()
    private let titleLabel = PassthroughLabel(labelWithString: "")
    private let placeholder = PassthroughLabel(labelWithString: "从这里开始写")

    private var geometry = Geometry()
    private var headX: CGFloat = 0
    private var scrollTarget: CGFloat?
    private var scrollLink: CADisplayLink?

    override init(frame frameRect: NSRect) {
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = false
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)
        textView = PaperTextView(frame: .zero, textContainer: container)
        super.init(frame: frameRect)
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    private func configure() {
        wantsLayer = true

        textView.delegate = self
        textView.layoutManager?.delegate = self
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.insertionPointColor = NSColor(srgbRed: 0.72, green: 0.40, blue: 0.08, alpha: 1)
        textView.selectedTextAttributes = [.backgroundColor: Theme.amber.withAlphaComponent(0.30)]
        // 打字机不替你改字
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
        // 窗口没有标题栏，嵌在顶部的查找栏会盖住红绿灯，所以用独立的查找面板
        textView.usesFindPanel = true
        textView.onKeySound = { [weak self] kind in
            guard let self else { return }
            onKeySound?(kind)
            if kind != .backspace { carriage.strike() }
            if kind == .carriageReturn { carriage.swingCharm() }
        }
        textView.onMouseSettled = { [weak self] in self?.trackCaret(animated: true) }

        scrollView.drawsBackground = false
        // 窗口没有标题栏，别让系统给正文顶部再垫一段
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.documentView = textView
        scrollView.onUserScroll = { [weak self] in self?.stopScrollAnimation() }
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true

        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.textColor = Theme.ink.withAlphaComponent(0.62)
        placeholder.textColor = Theme.ink.withAlphaComponent(0.34)
        textView.addSubview(titleLabel)
        textView.addSubview(placeholder)

        addSubview(backdrop)
        addSubview(scrollView)
        addSubview(carriage)

        let center = NotificationCenter.default
        center.addObserver(
            self, selector: #selector(clipBoundsChanged),
            name: NSView.boundsDidChangeNotification, object: scrollView.contentView
        )
        center.addObserver(
            self, selector: #selector(clipFrameChanged),
            name: NSView.frameDidChangeNotification, object: scrollView.contentView
        )

        applyTypography()
        applyLamp()
        carriage.setLEDs(leds)
    }

    // MARK: 载入与焦点

    /// 换一章：整篇替换，清空撤销记录，光标落在文末。
    func load(text: String) {
        stopScrollAnimation()
        textView.string = text
        applyAttributesToStorage()
        textView.undoManager?.removeAllActions()
        textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        updatePlaceholder()
        needsLayout = true
        layoutSubtreeIfNeeded()
        trackCaret(animated: false)
    }

    func focusText() {
        guard !isCovered, let window, window.firstResponder !== textView else { return }
        window.makeFirstResponder(textView)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopScrollAnimation()
        } else {
            focusText()
            #if DEBUG
            runDebugAutoType()
            #endif
        }
    }

    // MARK: 鼠标

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self
        ))
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointerMove?()
    }

    // MARK: 布局

    override func layout() {
        super.layout()
        backdrop.frame = bounds
        scrollView.frame = bounds
        carriage.frame = bounds
        relayout()
    }

    private func relayout() {
        guard bounds.width > 200, bounds.height > 200 else { return }
        var g = Geometry()
        g.size = bounds.size
        g.clipFrame = convert(scrollView.contentView.frame, from: scrollView)
        g.lineHeight = typography.lineHeight
        g.paperWidth = min(Metrics.maxPaperWidth, max(420, bounds.width - Metrics.sideRoom * 2)).rounded()
        g.paperX = ((bounds.width - g.paperWidth) / 2).rounded()
        let margin: CGFloat = g.paperWidth >= 720 ? 88 : 60
        g.textX = g.paperX + margin
        g.textWidth = g.paperWidth - margin * 2
        g.anchorY = (bounds.height * Metrics.anchorRatio).rounded()
        g.topPad = max(g.anchorY - g.clipFrame.minY - g.lineHeight, 0)
        guard g != geometry else { return }
        geometry = g

        textView.textContainer?.size = NSSize(width: g.textWidth, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: g.textX - g.clipFrame.minX, height: g.topPad)
        textView.minSize = NSSize(width: 0, height: g.clipFrame.height)

        backdrop.setPaper(x: g.paperX, width: g.paperWidth)
        carriage.layoutRail(
            minX: max(12, g.paperX - 72),
            maxX: min(bounds.width - 12, g.paperX + g.paperWidth + 72),
            anchorY: g.anchorY,
            // 挂在纸的左页边里，不碰正文
            charmX: g.paperX + 30
        )
        layoutLabels()
        applyLamp()
        syncScroll()
        trackCaret(animated: false)
    }

    private func layoutLabels() {
        let g = geometry
        let inset = textView.textContainerInset
        let titleHeight = ceil(titleLabel.intrinsicContentSize.height)
        titleLabel.frame = NSRect(
            x: inset.width, y: g.topPad - Metrics.titleOffset, width: g.textWidth, height: max(titleHeight, 20)
        )
        // 占位提示和正文第一行底部对齐
        let size = placeholder.intrinsicContentSize
        placeholder.frame = NSRect(
            x: inset.width + typography.indent, y: g.topPad + g.lineHeight - ceil(size.height),
            width: min(ceil(size.width) + 4, g.textWidth), height: ceil(size.height)
        )
    }

    private func updatePlaceholder() {
        placeholder.isHidden = (textView.textStorage?.length ?? 0) > 0
    }

    // MARK: 排版与灯光

    private func applyTypography() {
        let attributes = typography.attributes()
        textView.typingAttributes = attributes
        textView.defaultParagraphStyle = typography.paragraphStyle()
        applyAttributesToStorage()
        titleLabel.font = typography.nsFont(size: 15)
        placeholder.font = typography.nsFont()
        relayout()
        layoutLabels()
        trackCaret(animated: false)
    }

    private func applyAttributesToStorage() {
        guard let storage = textView.textStorage, !textView.hasMarkedText() else { return }
        storage.beginEditing()
        storage.setAttributes(typography.attributes(), range: NSRange(location: 0, length: storage.length))
        storage.endEditing()
    }

    private var lampOrigin: CGPoint {
        CGPoint(x: headX, y: geometry.anchorY + CarriageMetrics.lampY)
    }

    private func applyLamp() {
        // 范围 100% 时照到灯上方约四成高度，240% 时铺满
        let reach = CGFloat(lamp.range) * 0.42 * lampOrigin.y
        backdrop.setLight(
            isOn: lamp.isOn, level: lamp.level, spread: lamp.spread, reach: reach, paper: look.paper
        )
        backdrop.setLamp(origin: lampOrigin, duration: 0)
        carriage.setStyle(material: look.material, charm: look.charm, isNight: lamp.isOn)
    }

    // MARK: 跟随光标

    /// 让光标所在行回到滑轨上方，灯头移到光标的横坐标。
    private func trackCaret(animated: Bool) {
        guard geometry.size != .zero, !textView.isTrackingMouse,
              let layoutManager = textView.layoutManager, let container = textView.textContainer,
              let storage = textView.textStorage else { return }
        let selection = textView.selectedRange()
        guard selection.length == 0 else { return }
        layoutManager.ensureLayout(for: container)

        var lineRect: CGRect
        var caretX: CGFloat
        if selection.location >= storage.length {
            if storage.length > 0, layoutManager.extraLineFragmentTextContainer == nil {
                // 文末，且最后一行没有换行符
                let glyph = layoutManager.numberOfGlyphs - 1
                lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
                caretX = layoutManager.boundingRect(
                    forGlyphRange: NSRange(location: glyph, length: 1), in: container
                ).maxX
            } else {
                lineRect = layoutManager.extraLineFragmentRect
                caretX = layoutManager.extraLineFragmentUsedRect.minX
                if lineRect.height == 0 {
                    lineRect = CGRect(x: 0, y: 0, width: geometry.textWidth, height: geometry.lineHeight)
                    caretX = typography.indent
                }
            }
        } else {
            let glyph = layoutManager.glyphIndexForCharacter(at: selection.location)
            lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            caretX = lineRect.minX + layoutManager.location(forGlyphAt: glyph).x
        }

        // 导字板对着下一个字要落的位置，不压住刚打出来的字
        let x = geometry.textX + caretX + CGFloat(typography.size) * 0.8
        let minX = geometry.paperX + 24
        let maxX = geometry.paperX + geometry.paperWidth - 24
        let newHeadX = min(max(x, minX), maxX)
        // 小步是敲一个字，大步是回车或跳到别处
        let distance = abs(newHeadX - headX)
        let duration: CFTimeInterval = animated ? (distance > 60 ? 0.28 : 0.07) : 0
        headX = newHeadX
        carriage.setHead(x: headX, duration: duration)
        backdrop.setLamp(origin: lampOrigin, duration: duration)

        scroll(to: lineRect.minY, animated: animated)
    }

    // MARK: 滚动

    private func scroll(to y: CGFloat, animated: Bool) {
        let clip = scrollView.contentView
        let maxY = max(0, textView.frame.height - clip.bounds.height)
        let target = min(max(y, 0), maxY).rounded()
        guard animated, window != nil, abs(clip.bounds.origin.y - target) > 0.5 else {
            stopScrollAnimation()
            setScroll(target)
            return
        }
        scrollTarget = target
        if scrollLink == nil {
            let link = displayLink(target: self, selector: #selector(stepScroll(_:)))
            link.add(to: .main, forMode: .common)
            scrollLink = link
        }
    }

    @objc private func stepScroll(_ link: CADisplayLink) {
        guard let target = scrollTarget else {
            stopScrollAnimation()
            return
        }
        let current = scrollView.contentView.bounds.origin.y
        let dt = min(max(link.targetTimestamp - link.timestamp, 1.0 / 240), 1.0 / 30)
        var next = current + (target - current) * (1 - exp(-dt * 17))
        if abs(target - next) < 0.4 {
            next = target
            stopScrollAnimation()
        }
        setScroll(next)
    }

    private func setScroll(_ y: CGFloat) {
        let clip = scrollView.contentView
        guard clip.bounds.origin.y != y else {
            syncScroll()
            return
        }
        clip.scroll(to: NSPoint(x: 0, y: y))
        scrollView.reflectScrolledClipView(clip)
    }

    private func stopScrollAnimation() {
        scrollTarget = nil
        scrollLink?.invalidate()
        scrollLink = nil
    }

    /// 纸的上沿和颗粒跟着正文走。
    private func syncScroll() {
        let offset = scrollView.contentView.bounds.origin.y
        let paperTop = geometry.clipFrame.minY + geometry.topPad - Metrics.paperTopMargin - offset
        backdrop.setScroll(paperTop: paperTop, offset: offset)
    }

    @objc private func clipBoundsChanged(_ notification: Notification) {
        syncScroll()
    }

    @objc private func clipFrameChanged(_ notification: Notification) {
        needsLayout = true
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        updatePlaceholder()
        // 输入法组字过程中的拼音不算正文
        if !textView.hasMarkedText() {
            onTextChange?(textView.string)
        }
        trackCaret(animated: true)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if !textView.hasMarkedText() {
            textView.typingAttributes = typography.attributes()
        }
        trackCaret(animated: true)
    }

    // MARK: NSLayoutManagerDelegate

    func layoutManager(
        _ layoutManager: NSLayoutManager,
        shouldSetLineFragmentRect lineFragmentRect: UnsafeMutablePointer<NSRect>,
        lineFragmentUsedRect: UnsafeMutablePointer<NSRect>,
        baselineOffset: UnsafeMutablePointer<CGFloat>,
        in textContainer: NSTextContainer,
        forGlyphRange glyphRange: NSRange
    ) -> Bool {
        baselineOffset.pointee = typography.baselineOffset
        return true
    }

    // MARK: 调试

    #if DEBUG
    private var didStartAutoType = false

    /// 启动参数 `-TLAutoType "文字"`：逐字插入，走文本改动、保存、滚动这条路径。
    /// `-TLAutoKeys "text"`：合成按键事件送进 keyDown，连按键分类和打字声一起走；
    /// 写完后把每次按键的耗时记到 `-TLTimingFile <路径>`。
    private func runDebugAutoType() {
        guard !didStartAutoType else { return }
        let defaults = UserDefaults.standard
        if defaults.string(forKey: "TLScenario") == "mouse" {
            // 往应用自己的事件队列里投鼠标事件，走和真实鼠标完全相同的路径：
            // 先在某一行拖选一段，再在另一行单击。结果写到 `-TLTimingFile`。
            didStartAutoType = true
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1200))
                guard let self, let window else { return }
                let height = bounds.height
                func event(_ type: NSEvent.EventType, x: CGFloat, y: CGFloat) -> NSEvent? {
                    NSEvent.mouseEvent(
                        with: type, location: convert(NSPoint(x: x, y: y), to: nil), modifierFlags: [],
                        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                        context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1
                    )
                }
                func state(_ label: String) -> String {
                    let range = textView.selectedRange()
                    return "\(label): selection \(range.location)+\(range.length)  scrollY \(scrollView.contentView.bounds.origin.y)"
                        + "  tracking \(textView.isTrackingMouse)  viewHeight \(height)\n"
                }
                // 后台窗口的第一下点击会被系统当成“激活窗口”吃掉，所以按下事件直接交给文本视图，
                // 后续的拖动、抬起事件放进队列，由它自己的跟踪循环取走。
                func gesture(from start: CGPoint, to end: CGPoint, steps: Int) {
                    for step in 0..<steps {
                        let t = CGFloat(step + 1) / CGFloat(steps)
                        if let drag = event(.leftMouseDragged, x: start.x + (end.x - start.x) * t, y: start.y) {
                            NSApp.postEvent(drag, atStart: false)
                        }
                    }
                    if let up = event(.leftMouseUp, x: end.x, y: end.y) { NSApp.postEvent(up, atStart: false) }
                    if let down = event(.leftMouseDown, x: start.x, y: start.y) { textView.mouseDown(with: down) }
                }
                var report = state("start")
                // “写到渡口”那一行在当前行上面两行
                let lineY = geometry.anchorY - geometry.lineHeight * 2.5
                gesture(
                    from: CGPoint(x: geometry.textX + 60, y: lineY),
                    to: CGPoint(x: geometry.textX + 300, y: lineY), steps: 8
                )
                try? await Task.sleep(for: .milliseconds(900))
                report += state("after drag")
                let clickPoint = CGPoint(x: geometry.textX + 120, y: lineY - geometry.lineHeight * 2)
                gesture(from: clickPoint, to: clickPoint, steps: 0)
                try? await Task.sleep(for: .milliseconds(900))
                report += state("after click")
                if let path = defaults.string(forKey: "TLTimingFile") {
                    try? report.write(toFile: path, atomically: true, encoding: .utf8)
                }
            }
            return
        }
        if defaults.string(forKey: "TLScenario") == "find" {
            didStartAutoType = true
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1200))
                guard let self else { return }
                // 找到“编辑 > 查找 > 查找…”这个菜单项，把它自己的动作发给正文，和用户点菜单是同一条路
                func find(_ title: String, in menu: NSMenu?) -> NSMenuItem? {
                    for item in menu?.items ?? [] {
                        if item.title == title, item.action != nil, !item.hasSubmenu { return item }
                        if let hit = find(title, in: item.submenu) { return hit }
                    }
                    return nil
                }
                var report = "menu item not found\n"
                if let item = find("查找…", in: NSApp.mainMenu), let action = item.action {
                    let handled = NSApp.sendAction(action, to: textView, from: item)
                    report = "action \(NSStringFromSelector(action))  tag \(item.tag)  handled \(handled)\n"
                }
                try? await Task.sleep(for: .milliseconds(600))
                let windows = NSApp.windows.filter(\.isVisible)
                    .map { "\($0.className) \(Int($0.frame.width))x\(Int($0.frame.height))" }
                report += "windows " + windows.joined(separator: ", ") + "\n"
                if let path = defaults.string(forKey: "TLTimingFile") {
                    try? report.write(toFile: path, atomically: true, encoding: .utf8)
                }
            }
            return
        }
        let typed = defaults.string(forKey: "TLAutoType")
        let keys = defaults.string(forKey: "TLAutoKeys")
        guard typed != nil || keys != nil else { return }
        didStartAutoType = true
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            for character in (typed ?? "").replacingOccurrences(of: "\\n", with: "\n") {
                guard let self else { return }
                if character == "\n" {
                    textView.insertNewline(nil)
                } else {
                    textView.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0))
                }
                try? await Task.sleep(for: .milliseconds(12))
            }
            if defaults.bool(forKey: "TLQuitAfterType") {
                // 不等自动保存，立刻走正常的退出流程，看退出时有没有把最后几个字写盘
                NSApp.terminate(nil)
                return
            }
            var timings: [Double] = []
            for character in (keys ?? "").replacingOccurrences(of: "\\n", with: "\n") {
                guard let self else { return }
                let (text, code): (String, UInt16) = switch character {
                case "\n": ("\r", 36)
                case " ": (" ", 49)
                case "<": ("\u{7F}", 51)        // 脚本里用 < 表示退格
                default: (String(character), 0)
                }
                guard let event = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
                    context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code
                ) else { continue }
                let start = CACurrentMediaTime()
                textView.keyDown(with: event)
                timings.append((CACurrentMediaTime() - start) * 1000)
                try? await Task.sleep(for: .milliseconds(40))
            }
            if let path = defaults.string(forKey: "TLTimingFile"), !timings.isEmpty {
                let sorted = timings.sorted()
                let report = String(
                    format: "keys %d  median %.2f ms  max %.2f ms  marked %@\n",
                    timings.count, sorted[sorted.count / 2], sorted[sorted.count - 1],
                    self?.textView.hasMarkedText() == true ? "yes" : "no"
                )
                try? report.write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
    }
    #endif
}
