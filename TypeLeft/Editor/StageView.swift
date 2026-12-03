import AppKit
import QuartzCore

/// 整个打字机画面，自下而上三层：纸和灯光、正文、滑轨和灯头。
///
/// 打字机式滚动：光标所在的那一行始终停在滑轨上方的固定位置，
/// 写满一行，纸往上走一行；灯头横向跟着光标。
final class StageView: NSView, NSTextViewDelegate, NSLayoutManagerDelegate, NSTextStorageDelegate {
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
        didSet {
            guard chapterTitle != oldValue else { return }
            titleLabel.stringValue = chapterTitle
            // 标题是画进字的缓存里的，改名后要重画（目录里改了章节名，纸上马上跟着变）
            layoutLabels()
            textChangedEverywhere()
        }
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
    private let flatText = FlatTextView()
    /// 改动从正文的哪个字开始（还没处理）。正文和纸上卷那一段各自消费。
    private var flatDirtyChar: Int?
    /// 上次处理改动时正文的总高度：没变说明没有增减行，只重画改动所在的段落。
    private var flatUsedHeight: CGFloat = 0
    private let curlView = CurlView()
    private let curlShade = CurlShadeView()
    private var curlRefreshPending = false
    /// 灯头挪动的动画期间，每一帧都重画弯曲区的光斑，跟着动画走。
    private var lampLink: CADisplayLink?
    private var lampLinkUntil: CFTimeInterval = 0
    private var curl = CurlGeometry(bendY: 1, centerX: 0)
    /// 纸和正文那一层往窗口顶边以外多伸出去的高度，留给卷上去的那一段。
    private var overhang: CGFloat = 0
    private let backdrop = PaperBackdropView()
    private let scrollView = StageScrollView()
    private let textView: PaperTextView
    private let carriage = CarriageView()
    private let titleLabel = PassthroughLabel(labelWithString: "")
    private let placeholder = PassthroughLabel(labelWithString: String(localized: "从这里开始写"))

    private var geometry = Geometry()
    private var headX: CGFloat = 0
    private var lastStrike: CFTimeInterval = 0
    private var scrollTarget: CGFloat?
    private var scrollLink: CADisplayLink?

    override init(frame frameRect: NSRect) {
        let storage = NSTextStorage()
        let layoutManager = PaperLayoutManager()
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
        textView.textStorage?.delegate = self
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
        scrollView.onUserScroll = { [weak self] in
            self?.stopScrollAnimation()
            self?.scheduleCaretToHead()
        }
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true

        titleLabel.alignment = .center
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.textColor = Theme.ink.withAlphaComponent(0.62)
        placeholder.textColor = Theme.ink.withAlphaComponent(0.34)
        textView.addSubview(titleLabel)
        textView.addSubview(placeholder)
        // 标题和提示也由 FlatTextView 画，它们自己只留着位置
        titleLabel.alphaValue = 0
        placeholder.alphaValue = 0

        // 纸和正文放在同一层里一起弯；明暗和滑轨在它上面，不跟着弯
        holder.wantsLayer = true
        holder.addSubview(backdrop)
        holder.addSubview(scrollView)
        addSubview(holder)
        addSubview(flatText)
        addSubview(curlView)
        flatText.isHidden = UserDefaults.standard.bool(forKey: "TLHideFlat")
        flatText.render = { [weak self] rect in self?.renderText(in: rect) }
        flatText.prepare = { [weak self] in self?.consumeFlatEdits() }
        // 纸上卷那一段直接借正文的图块取字
        flatText.didRefresh = { [weak self] in self?.curlView.updateText() }
        curlView.textSource = { [weak self] y in self?.flatText.tile(containing: y) }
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
        flatText.invalidateAll()
        refreshFlat()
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
        // 平的那部分字从折弯线往下；没有弯曲时铺满
        let flatTop = Self.curlEnabled ? curl.bendY : 0
        flatText.frame = CGRect(x: 0, y: flatTop, width: bounds.width, height: bounds.height - flatTop)
        flatText.extraAbove = Self.curlEnabled ? ceil(curl.radius * CurlGeometry.maxAngle) + 2 : 0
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
        let hidden = (textView.textStorage?.length ?? 0) > 0
        guard placeholder.isHidden != hidden else { return }
        placeholder.isHidden = hidden
        textChangedEverywhere()
    }

    // MARK: 手动滚纸

    private var caretToHeadTask: Task<Void, Never>?

    /// 手动滚过纸以后，打字头对着的就是新的位置：停手一会儿，把光标挪到打字头上那个点指着的字缝。
    /// 像真打字机一样，纸滚到哪里就在哪里打字，按方向键也从这里开始。
    private func scheduleCaretToHead() {
        caretToHeadTask?.cancel()
        caretToHeadTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled else { return }
            self?.moveCaretToHead()
        }
    }

    private func moveCaretToHead() {
        guard !textView.hasMarkedText(), textView.selectedRange().length == 0 else { return }
        // 打字头上那个点，往上半行就是当前行的中间
        let point = NSPoint(
            x: headX - CarriageMetrics.dotOffset,
            y: geometry.anchorY - geometry.lineHeight / 2
        )
        let inText = textView.convert(point, from: self)
        let index = textView.characterIndexForInsertion(at: inText)
        guard index != NSNotFound, index != textView.selectedRange().location else { return }
        textView.setSelectedRange(NSRange(location: index, length: 0))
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

    /// 弯上去那一段要更新（灯光、纸色变了）。同一轮里只更新一次；要不要重画由 refreshCurl 按实际状态判断。
    private func setNeedsCurlRefresh() {
        guard Self.curlEnabled, !curlRefreshPending else { return }
        curlRefreshPending = true
        Task { [weak self] in
            self?.curlRefreshPending = false
            self?.refreshCurl()
        }
    }

    private var curlPaperValid = false
    private var curlLightValid = false
    private var curlLightKey: PaperBackdropView.LightKey?
    private var curlPaperKey: PaperBackdropView.PaperKey?

    /// 弯曲区顶上那一行，在正文视图里的 y。
    private var curlRegionTop: CGFloat {
        let textOrigin = textView.convert(NSPoint.zero, to: holder)
        return overhang + curl.bendY - curlView.sourceHeight - textOrigin.y
    }

    /// 弯上去那一段。字借用正文的图块（`FlatTextView`），纸用颗粒贴图画好一段缓存，光斑单独一层钉在窗口上。
    /// 滚动时只挪取图的位置；纸的颗粒按周期循环，缓存外面的位置换成缓存里等价的位置，不用重画。
    private func refreshCurl() {
        guard Self.curlEnabled, window != nil, curl.bendY > 1 else { return }
        curlView.configure(curl: curl)
        curlView.setTextColumn(x: geometry.paperX, width: geometry.paperWidth)
        let top = curlRegionTop
        let t0 = CACurrentMediaTime()
        let paperKey = backdrop.paperKey
        if paperKey != curlPaperKey { curlPaperValid = false }
        var paperTop = top
        if curlPaperValid, !curlView.paperRange.contains(top) {
            // 纸的上沿不在缓存和弯曲区里时，颗粒是纯循环的，挪整数个周期取图
            let period = backdrop.grainPeriod
            let range = curlView.paperRange
            if period > 0, paperTopDoc < range.lowerBound - 2, paperTopDoc < top - 2 {
                let shifted = top + ((range.lowerBound - top) / period).rounded(.up) * period
                if range.contains(shifted) { paperTop = shifted } else { curlPaperValid = false }
            } else {
                curlPaperValid = false
            }
        }
        if !curlPaperValid {
            renderCurlPaper(top: top)
            curlPaperKey = paperKey
            paperTop = top
        }
        let t1 = CACurrentMediaTime()
        // 纸的上沿在弯曲区里的时候，光要按纸的轮廓重新裁
        let paperEdgeInRegion = backdrop.paperTopEdge > overhang + curl.bendY - curlView.sourceHeight - 40
        let lightKey = backdrop.lightKey(edgeMatters: paperEdgeInRegion)
        if !curlLightValid || lightKey != curlLightKey {
            renderCurlLight()
            curlLightKey = lightKey
        }
        let t2 = CACurrentMediaTime()
        curlView.scroll(to: top, paperTop: paperTop)
        if DebugLog.frames {
            FileHandle.standardError.write(String(
                format: "curl paper %.2f text 0 light %.2f\n", (t1 - t0) * 1000, (t2 - t1) * 1000
            ).data(using: .utf8)!)
        }
    }

    /// 纸的上沿在正文坐标里的位置。
    private var paperTopDoc: CGFloat { geometry.topPad - Metrics.paperTopMargin }

    private func renderCurlPaper(top: CGFloat) {
        // 余量取颗粒周期的一半：缓存里能放下弯曲区的位置正好有一个周期那么长，任何位置都能换进来
        let margin = max(backdrop.grainPeriod / 2, 120)
        let height = curlView.sourceHeight + margin * 2
        let holderTop = top - margin + textView.convert(NSPoint.zero, to: holder).y
        // 和下面平的那块用一样的分辨率，颗粒才对得上
        let scale = window?.backingScaleFactor ?? 2
        let image = Draw.image(size: CGSize(width: bounds.width, height: height), scale: scale) { context in
            context.translateBy(x: 0, y: -holderTop)
            backdrop.drawPaper(in: context)
        }
        curlView.setPaper(image, top: top - margin, height: height)
        curlPaperValid = true
    }

    /// 把正文坐标里 `rect` 这一块的字（含标题、空白时的提示）画成透明底的图。正文和纸上卷那一段共用。
    private func renderText(in rect: CGRect) -> CGImage? {
        guard let layoutManager = textView.layoutManager as? PaperLayoutManager,
              let container = textView.textContainer else { return nil }
        let containerOrigin = textView.textContainerOrigin
        let glyphs = layoutManager.glyphRange(
            forBoundingRect: rect.offsetBy(dx: -containerOrigin.x, dy: -containerOrigin.y), in: container
        )
        let labels = [titleLabel, placeholder].filter { !$0.isHidden && $0.frame.intersects(rect) }
        guard glyphs.length > 0 || !labels.isEmpty else { return nil }
        let scale = window?.backingScaleFactor ?? 2
        return Draw.image(size: rect.size, scale: scale) { context in
            context.translateBy(x: -rect.minX, y: -rect.minY)
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            if glyphs.length > 0 {
                layoutManager.drawsGlyphs = true
                layoutManager.drawGlyphs(forGlyphRange: glyphs, at: containerOrigin)
                layoutManager.drawsGlyphs = false
            }
            for label in labels {
                label.attributedStringValue.draw(in: label.frame)
            }
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    // MARK: 平的那部分字

    /// 本视图里 `flatText` 顶边对着正文的哪里。
    private var flatDocTop: CGFloat {
        flatText.frame.minY - textView.convert(NSPoint.zero, to: self).y
    }

    private func refreshFlat() {
        let scale = window?.backingScaleFactor ?? 2
        let docX = textView.convert(NSPoint.zero, to: self).x
        flatText.configure(
            columnX: geometry.paperX, width: geometry.paperWidth, docXOffset: geometry.paperX - docX, scale: scale
        )
        flatText.scroll(docTop: flatDocTop)
    }

    /// 处理积下来的改动：没增减行，只重画改动所在的段落；增减了行，从改动那一行往下都重画。
    private func consumeFlatEdits() {
        guard let location = flatDirtyChar, let layoutManager = textView.layoutManager,
              let container = textView.textContainer, let storage = textView.textStorage else { return }
        flatDirtyChar = nil
        layoutManager.ensureLayout(for: container)
        let usedHeight = layoutManager.usedRect(for: container).height
        defer { flatUsedHeight = usedHeight }
        guard storage.length > 0 else {
            flatText.invalidate(from: 0)
            return
        }
        let origin = textView.textContainerOrigin
        let paragraph = (storage.string as NSString).paragraphRange(for: NSRange(location: min(location, storage.length - 1), length: 0))
        let glyphs = layoutManager.glyphRange(forCharacterRange: paragraph, actualCharacterRange: nil)
        var rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: container).offsetBy(dx: origin.x, dy: origin.y)
        // 文末没有字的那一行（刚回车）也算进去
        if location >= storage.length - 1, !layoutManager.extraLineFragmentRect.isEmpty {
            rect = rect.union(layoutManager.extraLineFragmentRect.offsetBy(dx: origin.x, dy: origin.y))
        }
        if usedHeight != flatUsedHeight {
            flatText.invalidate(from: rect.minY - 4)
        } else {
            flatText.invalidate(docRange: (rect.minY - 4)...(rect.maxY + 4))
        }
    }

    /// 排版、标题、整章内容变了：正文和纸上卷那一段的字全部重画。
    private func textChangedEverywhere() {
        flatText.invalidateAll()
    }

    // MARK: NSTextStorageDelegate

    func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange, changeInLength delta: Int
    ) {
        // 输入法组字、改属性也走这里，比 textDidChange 全
        flatDirtyChar = min(flatDirtyChar ?? editedRange.location, editedRange.location)
        flatText.needsLayout = true
    }

    private func followLamp(for seconds: CFTimeInterval) {
        guard Self.curlEnabled, window != nil else { return }
        lampLinkUntil = max(lampLinkUntil, CACurrentMediaTime() + seconds + 0.05)
        guard lampLink == nil else { return }
        let link = displayLink(target: self, selector: #selector(stepLamp(_:)))
        link.add(to: .main, forMode: .common)
        lampLink = link
    }

    @objc private func stepLamp(_ link: CADisplayLink) {
        refreshCurl()
        if CACurrentMediaTime() > lampLinkUntil, !backdrop.isLampMoving {
            lampLink?.invalidate()
            lampLink = nil
            refreshCurl()
        }
    }

    private func renderCurlLight() {
        let sourceTop = overhang + curl.bendY - curlView.sourceHeight
        // 光斑本身就是糊的（原图每点只有半个像素），半倍清晰度就够
        let image = Draw.image(size: CGSize(width: bounds.width, height: curlView.sourceHeight), scale: 0.5) { context in
            context.translateBy(x: 0, y: -sourceTop)
            backdrop.drawLight(in: context)
        }
        curlView.setLight(image)
        curlLightValid = true
        if let path = UserDefaults.standard.string(forKey: "TLDumpCurlLight"), let image {
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: path))
            FileHandle.standardError.write("light dumped: sourceTop \(sourceTop) size \(image.width)x\(image.height)\n".data(using: .utf8)!)
        }
    }

    /// 排版、章节、尺寸变了：弯曲区全部重画。
    private func invalidateCurl() {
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
        flatText.invalidateAll()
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
        setNeedsCurlRefresh()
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

        // 打字头上的点对着插入位置（光标所在的字缝），所以打字头的中线在它右边一点
        let x = geometry.textX + caretX + CarriageMetrics.dotOffset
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
        // 灯头移动了，弯上去那一段的光斑也要跟着挪；有动画就一帧一帧跟
        setNeedsCurlRefresh()
        if duration > 0 { followLamp(for: duration + delay) }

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

    private var lastStepTime: CFTimeInterval = 0

    @objc private func stepScroll(_ link: CADisplayLink) {
        let stepStart = CACurrentMediaTime()
        defer {
            if DebugLog.frames {
                let gap = lastStepTime > 0 ? (stepStart - lastStepTime) * 1000 : 0
                FileHandle.standardError.write(String(
                    format: "frame work %.2f ms  gap %.1f ms\n", (CACurrentMediaTime() - stepStart) * 1000, gap
                ).data(using: .utf8)!)
            }
            lastStepTime = scrollLink == nil ? 0 : stepStart
        }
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
        // 滚动时当场更新：弯上去的那一段和下面平的部分要在同一帧里更新，否则交接处会错开
        refreshFlat()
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
        if defaults.string(forKey: "TLScenario") == "marked" {
            // 模拟输入法组字：先放一段带下划线的拼音，看纸上能不能显示
            didStartAutoType = true
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(1200))
                self?.textView.setMarkedText(
                    "ni hao", selectedRange: NSRange(location: 6, length: 0),
                    replacementRange: NSRange(location: NSNotFound, length: 0)
                )
            }
            return
        }
        if defaults.string(forKey: "TLScenario") == "scroll" {
            // 像用户拨滚轮一样，一小步一小步往回滚，用来连拍看滚动中的画面
            didStartAutoType = true
            Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(3000))
                let frames = defaults.integer(forKey: "TLScrollFrames") > 0 ? defaults.integer(forKey: "TLScrollFrames") : 240
                for _ in 0..<frames {
                    guard let self else { return }
                    let clip = scrollView.contentView
                    let step = CGFloat(max(defaults.double(forKey: "TLScrollStep"), 2))
                    clip.scroll(to: NSPoint(x: 0, y: max(clip.bounds.origin.y - step, 0)))
                    scrollView.reflectScrolledClipView(clip)
                    try? await Task.sleep(for: .milliseconds(16))
                }
                guard let self, defaults.integer(forKey: "TLScrollFrames") > 0 else { return }
                // 像用户滚完停手：光标应该挪到打字头指着的地方，再按一下上方向键
                let before = textView.selectedRange().location
                scrollView.onUserScroll?()
                try? await Task.sleep(for: .milliseconds(500))
                let after = textView.selectedRange().location
                let ns = textView.string as NSString
                let around = ns.substring(with: NSRange(location: max(after - 6, 0), length: min(12, ns.length - max(after - 6, 0))))
                var report = "caret before \(before) after \(after) around «\(around)»\n"
                if let up = NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window?.windowNumber ?? 0,
                    context: nil, characters: "\u{F700}", charactersIgnoringModifiers: "\u{F700}", isARepeat: false, keyCode: 126
                ) { textView.keyDown(with: up) }
                try? await Task.sleep(for: .milliseconds(500))
                report += "after up-arrow \(textView.selectedRange().location)  scrollY \(scrollView.contentView.bounds.origin.y)\n"
                if let path = defaults.string(forKey: "TLTimingFile") {
                    try? report.write(toFile: path, atomically: true, encoding: .utf8)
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
                if let item = find("查找…", in: NSApp.mainMenu) ?? find("Find…", in: NSApp.mainMenu), let action = item.action {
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
                case "↑": ("\u{F700}", 126)
                case "↓": ("\u{F701}", 125)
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
