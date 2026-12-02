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
    var onDropFiles: (([URL]) -> Void)?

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

    private let holder = PaperHolderView()
    private let curlView = CurlView()
    private let curlShade = CurlShadeView()
    private var curlRefreshPending = false
    private var curlFollowUp: Task<Void, Never>?
    private var curl = CurlGeometry(bendY: 1, centerX: 0)
    /// 纸和正文那一层往窗口顶边以外多伸出去的高度，留给卷上去的那一段。
    private var overhang: CGFloat = 0
    private let backdrop = PaperBackdropView()
    private let scrollView = StageScrollView()
    private let textView: PaperTextView
    private let carriage = CarriageView()
    private let titleLabel = PassthroughLabel(labelWithString: "")
    private let placeholder = PassthroughLabel(labelWithString: "从这里开始写")

    private var geometry = Geometry()
    private var headX: CGFloat = 0
    private var lastStrike: CFTimeInterval = 0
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
        // 没有光标：位置由打字头来指，下一个字就打在它顶上那个点对着的地方
        textView.insertionPointColor = .clear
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
            if kind == .key || kind == .space {
                // 向上顶到字的中间：行底到导字板的间隙，加上大半个字高
                let travel = CarriageMetrics.capGap + CarriageMetrics.capHeight / 2 + typography.lineHeight * 0.4
                carriage.strike(travel: travel)
                lastStrike = CACurrentMediaTime()
                // 击打的震动传到滑轨上，吊坠跟着轻轻一颤
                carriage.nudgeCharm(Bool.random() ? 0.34 : -0.34)
            }
            if kind == .carriageReturn { carriage.nudgeCharm(1.5) }
        }
        textView.onMouseSettled = { [weak self] in self?.trackCaret(animated: true) }
        textView.onDropFiles = { [weak self] urls in self?.onDropFiles?(urls) }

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

        // 纸和正文放在同一层里一起弯；明暗和滑轨在它上面，不跟着弯
        holder.wantsLayer = true
        holder.addSubview(backdrop)
        holder.addSubview(scrollView)
        addSubview(holder)
        addSubview(curlView)
        addSubview(curlShade)

        addSubview(carriage)
        textView.remapLocation = { [weak self] location in
            guard let self else { return location }
            return convert(curl.source(of: convert(location, from: nil)), to: nil)
        }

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
        invalidateCurl()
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
        // 折弯线放在打字行上方一半的位置：下面几行是平的，再往上开始朝后卷
        let anchor = (bounds.height * Metrics.anchorRatio).rounded()
        curl = CurlGeometry(bendY: (anchor * 0.5).rounded(), centerX: bounds.midX)
        overhang = ceil(curl.overhang) + 24
        if !Self.curlEnabled {
            curl = CurlGeometry(bendY: 0, centerX: bounds.midX)
            overhang = 0
        }
        holder.frame = CGRect(x: 0, y: -overhang, width: bounds.width, height: bounds.height + overhang)
        backdrop.frame = holder.bounds
        scrollView.frame = holder.bounds
        curlView.frame = CGRect(x: 0, y: 0, width: bounds.width, height: curl.bendY)
        curlShade.frame = curlView.frame
        carriage.frame = bounds
        applyCurl()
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
        let railMinX = max(12, g.paperX - 72)
        carriage.layoutRail(
            minX: railMinX,
            maxX: min(bounds.width - 12, g.paperX + g.paperWidth + 72),
            anchorY: g.anchorY,
            // 挂在左端卡箍右边的杆身上，落在纸的左页边里
            charmX: max(railMinX + HeadArt.knobSize.width + 18, g.paperX + 30)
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

    // MARK: 纸的弯曲

    /// 纸的上半截向后卷的效果。`-TLCurl NO` 可以关掉。
    private static let curlEnabled = UserDefaults.standard.object(forKey: "TLCurl") as? Bool ?? true

    private func applyCurl() {
        curlView.isHidden = !Self.curlEnabled
        curlShade.isHidden = !Self.curlEnabled
        curlShade.update(curl: curl, strength: lamp.isOn ? 0.5 : 0.4)
        invalidateCurl()
    }

    /// 上半截的画面变了（打字、滚动、灯光、选区），弯上去的那一段要重拍。同一轮里只拍一次。
    private func setNeedsCurlRefresh() {
        guard Self.curlEnabled else { return }
        curlLightValid = false
        if !curlRefreshPending {
            curlRefreshPending = true
            Task { [weak self] in
                self?.curlRefreshPending = false
                self?.refreshCurl()
            }
        }
        // 灯光移动有动画，等它停稳了再补拍一次
        curlFollowUp?.cancel()
        curlFollowUp = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(340))
            guard !Task.isCancelled else { return }
            // 停手以后把字也整个重画一遍，万一有判断漏掉的改动（替换、撤销）也能对上
            self?.curlTextValid = false
            self?.refreshCurl()
        }
    }

    /// 纸和字的缓存在弯曲区上下各多画这么高，滚动时在这个范围里只挪取图的位置。
    private static let curlMargin: CGFloat = 360
    private var curlTextValid = false
    private var curlPaperValid = false
    private var curlLightValid = false
    /// 改动从正文的哪个字开始（还没检查是否影响弯曲区）。
    private var pendingEditLocation: Int?
    /// 上次画字以后，改过的地方最靠上到哪里（正文坐标）。它卷进弯曲区时才需要重画。
    private var curlTextDirtyTop: CGFloat = .infinity

    /// 弯曲区顶上那一行，在正文视图里的 y。
    private var curlRegionTop: CGFloat {
        let textOrigin = textView.convert(NSPoint.zero, to: holder)
        return overhang - curl.overhang - textOrigin.y
    }

    /// 弯上去那一段。字直接按排版画（不拍正文视图——滑得快时，刚滚进来的字它还没画，拍出来会错位），
    /// 纸用颗粒贴图画，光斑单独一层钉在窗口上。纸和字画成带余量的缓存，滚动时只挪位置。
    private func refreshCurl() {
        guard Self.curlEnabled, window != nil, curl.bendY > 1 else { return }
        if let location = pendingEditLocation {
            pendingEditLocation = nil
            curlTextDirtyTop = min(curlTextDirtyTop, editedLineTop(at: location))
        }
        curlView.configure(curl: curl)
        let top = curlRegionTop
        if curlTextDirtyTop < top + curlView.sourceHeight { curlTextValid = false }
        let t0 = CACurrentMediaTime()
        if !curlPaperValid || !curlView.paperCovers(top) { renderCurlPaper(top: top) }
        let t1 = CACurrentMediaTime()
        if !curlTextValid || !curlView.textCovers(top) { renderCurlText(top: top) }
        let t2 = CACurrentMediaTime()
        // 纸的上沿在弯曲区里的时候，光要按纸的轮廓重新裁
        let paperEdgeInRegion = backdrop.paperTopEdge > overhang - curl.overhang - 40
        if !curlLightValid || paperEdgeInRegion { renderCurlLight() }
        curlView.scroll(to: top)
        if UserDefaults.standard.bool(forKey: "TLDebugCurl") {
            FileHandle.standardError.write(String(
                format: "curl paper %.1f ms  text %.1f ms  light+scroll %.1f ms\n",
                (t1 - t0) * 1000, (t2 - t1) * 1000, (CACurrentMediaTime() - t2) * 1000
            ).data(using: .utf8)!)
        }
    }

    private func renderCurlPaper(top: CGFloat) {
        let margin = Self.curlMargin
        let height = curlView.sourceHeight + margin * 2
        let holderTop = top - margin + textView.convert(NSPoint.zero, to: holder).y
        // 纸是糊的、又被压扁了，一倍分辨率就够
        let image = Draw.image(size: CGSize(width: bounds.width, height: height), scale: 1) { context in
            context.translateBy(x: 0, y: -holderTop)
            backdrop.drawPaper(in: context)
        }
        curlView.setPaper(image, top: top - margin, height: height)
        curlPaperValid = true
    }

    private func renderCurlText(top: CGFloat) {
        guard let layoutManager = textView.layoutManager, let container = textView.textContainer else { return }
        let margin = Self.curlMargin
        let height = curlView.sourceHeight + margin * 2
        let source = CGRect(
            x: -textView.convert(NSPoint.zero, to: holder).x, y: top - margin, width: bounds.width, height: height
        )
        let containerOrigin = textView.textContainerOrigin
        let glyphs = layoutManager.glyphRange(
            forBoundingRectWithoutAdditionalLayout: source.offsetBy(dx: -containerOrigin.x, dy: -containerOrigin.y),
            in: container
        )
        let labels = [titleLabel, placeholder].filter { !$0.isHidden && $0.frame.intersects(source) }
        let scale = window?.backingScaleFactor ?? 2
        let image = Draw.image(size: source.size, scale: scale) { context in
            context.translateBy(x: -source.minX, y: -source.minY)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            if glyphs.length > 0 {
                layoutManager.drawGlyphs(forGlyphRange: glyphs, at: containerOrigin)
            }
            for label in labels {
                label.attributedStringValue.draw(in: label.frame)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
        curlView.setText(image, top: source.minY, height: height)
        curlTextValid = true
        curlTextDirtyTop = .infinity
    }

    private func renderCurlLight() {
        let sourceTop = overhang - curl.overhang
        let image = Draw.image(size: CGSize(width: bounds.width, height: curlView.sourceHeight), scale: 1) { context in
            context.translateBy(x: 0, y: -sourceTop)
            backdrop.drawLight(in: context)
        }
        curlView.setLight(image)
        curlLightValid = true
    }

    /// 改动所在那一行的顶（正文坐标）。
    private func editedLineTop(at location: Int) -> CGFloat {
        guard let layoutManager = textView.layoutManager, let storage = textView.textStorage,
              storage.length > 0 else { return -.infinity }
        let glyph = layoutManager.glyphIndexForCharacter(at: min(location, storage.length - 1))
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil, withoutAdditionalLayout: true)
        return line.minY + textView.textContainerOrigin.y
    }

    /// 排版、章节、尺寸变了：弯曲区全部重画。
    private func invalidateCurl() {
        curlTextValid = false
        curlPaperValid = false
        curlLightValid = false
        setNeedsCurlRefresh()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        applyCurl()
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
        invalidateCurl()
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

    /// 灯口在纸那一层里的位置（那一层比窗口顶边高出 `overhang`）。
    private var backdropLampOrigin: CGPoint {
        CGPoint(x: lampOrigin.x, y: lampOrigin.y + overhang)
    }

    private func applyLamp() {
        // 范围 100% 时照到灯上方约四成高度，240% 时铺满
        let reach = CGFloat(lamp.range) * 0.42 * lampOrigin.y
        backdrop.setLight(
            isOn: lamp.isOn, level: lamp.level, spread: lamp.spread, reach: reach, paper: look.paper
        )
        backdrop.setLamp(origin: backdropLampOrigin, duration: 0)
        curlShade.update(curl: curl, strength: lamp.isOn ? 0.5 : 0.4)
        curlPaperValid = false
        setNeedsCurlRefresh()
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

        // 打字头对着下一个字的字位正中
        let x = geometry.textX + caretX + CGFloat(typography.size) * 0.5
        let minX = geometry.paperX + 24
        let maxX = geometry.paperX + geometry.paperWidth - 24
        let newHeadX = min(max(x, minX), maxX)
        // 小步是敲一个字，大步是回车或跳到别处
        let distance = abs(newHeadX - headX)
        let duration: CFTimeInterval = animated ? (distance > 60 ? 0.28 : 0.07) : 0
        // 刚敲了键：等打字头顶上去、开始回落，再横移到下一格，字才像是它打出来的
        let justStruck = CACurrentMediaTime() - lastStrike < 0.05
        let delay = animated && justStruck ? CarriageView.strikeHold : 0
        headX = newHeadX
        carriage.setHead(x: headX, duration: duration, delay: delay)
        backdrop.setLamp(origin: backdropLampOrigin, duration: duration, delay: delay)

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
        backdrop.setScroll(paperTop: paperTop + overhang, offset: offset)
        // 滚动时当场重拍：弯上去的那一段和下面平的部分要在同一帧里更新，否则交接处会错开
        refreshCurl()
        carriage.setScroll(offset)
    }

    @objc private func clipBoundsChanged(_ notification: Notification) {
        syncScroll()
    }

    @objc private func clipFrameChanged(_ notification: Notification) {
        needsLayout = true
    }

    // MARK: NSTextViewDelegate

    func textDidChange(_ notification: Notification) {
        if let location = (notification.object as? NSTextView)?.rangeForUserTextChange.location ?? Optional(0) {
            pendingEditLocation = min(pendingEditLocation ?? location, location == NSNotFound ? 0 : location)
        }
        updatePlaceholder()
        // 输入法组字过程中的拼音不算正文
        if !textView.hasMarkedText() {
            onTextChange?(textView.string)
        }
        trackCaret(animated: true)
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        setNeedsCurlRefresh()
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
        if defaults.bool(forKey: "TLSlowMo") {
            // 把灯头和光斑的动画放慢到十几分之一，方便截到击打的中间过程
            carriage.layer?.speed = 0.07
            backdrop.layer?.speed = 0.07
        }
        if defaults.string(forKey: "TLScenario") == "scroll" {
            // 像用户拨滚轮一样，一小步一小步往回滚，用来连拍看滚动中的画面
            didStartAutoType = true
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(3000))
                for _ in 0..<240 {
                    guard let self else { return }
                    let clip = scrollView.contentView
                    let step = CGFloat(max(defaults.double(forKey: "TLScrollStep"), 2))
                    clip.scroll(to: NSPoint(x: 0, y: max(clip.bounds.origin.y - step, 0)))
                    scrollView.reflectScrolledClipView(clip)
                    try? await Task.sleep(for: .milliseconds(16))
                }
            }
            return
        }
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
