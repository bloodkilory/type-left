import AppKit
import QuartzCore

/// 正文排版用的布局管理器。平时不让文本框自己画字（`drawsGlyphs` 为 false）：
/// 字统一由 `FlatTextView` 和纸上卷那一段画，两边出自同一套缓存、同一帧更新，交接处才不会错开。
/// 文本框照常负责输入、选区和输入法，选区的底色还是它画。
nonisolated final class PaperLayoutManager: NSLayoutManager, @unchecked Sendable {
    nonisolated(unsafe) var drawsGlyphs = false

    override func drawGlyphs(forGlyphRange glyphsToShow: NSRange, at origin: NSPoint) {
        guard drawsGlyphs else { return }
        super.drawGlyphs(forGlyphRange: glyphsToShow, at: origin)
    }
}

/// 纸上的字。按固定高度切成图块缓存，滚动时只挪图块的位置，不重画；改了字只重画受影响的图块。
/// 平的那部分直接显示这些图块，纸上卷那一段也借用同一批图块（见 `tile(containing:)`），
/// 所以两边永远是同一份字、同一帧更新。不接收鼠标。
final class FlatTextView: NSView {
    /// 图块的高度（点）。小一点，单块画得快。
    static let tileHeight: CGFloat = 192
    /// 看得见的范围外，上下各预备这么多，放到空闲的时候一块一块画。
    static let prefetch: CGFloat = 640

    /// 画一块：给出正文坐标里的矩形，返回这块的字（透明底）。
    var render: ((CGRect) -> CGImage?)?
    /// 每次刷新前调用，处理积下来的改动、决定哪些图块要重画。
    var prepare: (() -> Void)?
    /// 图块有变化（重画、换位置）以后调用：纸上卷那一段要跟着换图。
    var didRefresh: (() -> Void)?
    /// 视图上方还要借用多高的图块（纸上卷那一段取字的范围），也要备好。
    var extraAbove: CGFloat = 0

    private let root = CALayer()
    private var tiles: [Int: CALayer] = [:]
    private var valid: Set<Int> = []
    private var columnX: CGFloat = 0
    private var columnWidth: CGFloat = 0
    private var docXOffset: CGFloat = 0
    private var scale: CGFloat = 0
    /// 本视图顶边对着正文的哪里。
    private var docTop: CGFloat = 0
    private var prefetchScheduled = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        layer = root
        wantsLayer = true
        root.isGeometryFlipped = true
        // 视图上方借给纸上卷那一段的图块不在这里显示
        root.masksToBounds = true
        root.actions = ["sublayers": NSNull()]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    // 这个视图的图层是自己托管的，系统不会因为“需要重画”来调它；改用布局阶段刷新，
    // 布局在同一轮提交之前进行，和改动同一帧上屏
    override func layout() {
        super.layout()
        refresh()
    }

    private func setNeedsRefresh() {
        needsLayout = true
    }

    /// 横向范围、清晰度变了，全部重画。
    func configure(columnX: CGFloat, width: CGFloat, docXOffset: CGFloat, scale: CGFloat) {
        guard columnX != self.columnX || width != columnWidth || docXOffset != self.docXOffset || scale != self.scale
        else { return }
        self.columnX = columnX
        columnWidth = width
        self.docXOffset = docXOffset
        self.scale = scale
        invalidateAll()
    }

    func invalidateAll() {
        valid.removeAll()
        setNeedsRefresh()
    }

    /// 正文坐标里这一段要重画。
    func invalidate(docRange: ClosedRange<CGFloat>) {
        let first = index(at: docRange.lowerBound), last = index(at: docRange.upperBound)
        guard first <= last else { return }
        for index in first...last { valid.remove(index) }
        setNeedsRefresh()
    }

    /// 从正文坐标 `y` 往下全部重画（插入、删除了行，下面的字都挪了）。
    func invalidate(from y: CGFloat) {
        let first = index(at: y)
        valid = valid.filter { $0 < first }
        setNeedsRefresh()
    }

    /// 盖住正文坐标 `y` 的那一块图。
    func tile(containing y: CGFloat) -> (image: CGImage?, top: CGFloat)? {
        let index = index(at: y)
        guard let layer = tiles[index], valid.contains(index) else { return nil }
        return (layer.contents.map { $0 as! CGImage }, CGFloat(index) * Self.tileHeight)
    }

    /// 滚动：本视图顶边对着正文的 `docTop`。当场挪好图块，看得见的缺了当场画。
    func scroll(docTop: CGFloat) {
        self.docTop = docTop
        refresh()
    }

    private func index(at y: CGFloat) -> Int { Int((y / Self.tileHeight).rounded(.down)) }

    private func layer(for index: Int) -> CALayer {
        if let layer = tiles[index] { return layer }
        let layer = CALayer()
        // 加进来、移出去都不要淡入淡出：图块滚进滚出时默认的淡变会叠出半透明的重影
        layer.actions = [
            "contents": NSNull(), "position": NSNull(), "bounds": NSNull(), "hidden": NSNull(),
            kCAOnOrderIn: NSNull(), kCAOnOrderOut: NSNull(),
        ]
        layer.contentsGravity = .resize
        root.addSublayer(layer)
        tiles[index] = layer
        return layer
    }

    private func draw(_ index: Int) {
        let top = CGFloat(index) * Self.tileHeight
        let layer = layer(for: index)
        let t0 = CACurrentMediaTime()
        layer.contents = render?(CGRect(x: docXOffset, y: top, width: columnWidth, height: Self.tileHeight))
        if DebugLog.frames {
            FileHandle.standardError.write(String(format: "tile %d %.2f ms\n", index, (CACurrentMediaTime() - t0) * 1000).data(using: .utf8)!)
        }
        layer.contentsScale = scale
        valid.insert(index)
    }

    private func refresh() {
        prepare?()
        guard columnWidth > 0, scale > 0, bounds.height > 0 else { return }
        // 看得见的（含纸上卷那一段借用的）：缺了当场画
        let needFirst = index(at: docTop - extraAbove), needLast = index(at: docTop + bounds.height)
        // 预备的：空闲时再画；更远的扔掉
        let keepFirst = index(at: docTop - extraAbove - Self.prefetch)
        let keepLast = index(at: docTop + bounds.height + Self.prefetch)
        for (index, layer) in tiles where index < keepFirst || index > keepLast {
            layer.removeFromSuperlayer()
            tiles[index] = nil
            valid.remove(index)
        }
        for index in needFirst...needLast where !valid.contains(index) {
            draw(index)
        }
        for (index, layer) in tiles {
            let top = CGFloat(index) * Self.tileHeight
            // 改动直接落在这一轮的隐式事务里，和纸上卷那一段、纸的底纹同一帧上屏
            layer.frame = CGRect(x: columnX, y: top - docTop, width: columnWidth, height: Self.tileHeight)
        }
        didRefresh?()
        if (keepFirst...keepLast).contains(where: { !valid.contains($0) }) { schedulePrefetch() }
    }

    /// 空闲时画一块预备的图块，画完再排下一块。每次只画一块，不会挡住下一帧。
    private func schedulePrefetch() {
        guard !prefetchScheduled else { return }
        prefetchScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            prefetchScheduled = false
            guard columnWidth > 0 else { return }
            let keepFirst = index(at: docTop - extraAbove - Self.prefetch)
            let keepLast = index(at: docTop + bounds.height + Self.prefetch)
            // 先画离看得见的范围近的
            let center = index(at: docTop + bounds.height / 2)
            guard let next = (keepFirst...keepLast).filter({ !valid.contains($0) })
                .min(by: { abs($0 - center) < abs($1 - center) }) else { return }
            draw(next)
            let top = CGFloat(next) * Self.tileHeight
            tiles[next]?.frame = CGRect(x: columnX, y: top - docTop, width: columnWidth, height: Self.tileHeight)
            schedulePrefetch()
        }
    }
}

/// 调试用的计时日志开关。启动时读一次；正式版里永远是关的，不在每帧、每次按键时去读偏好。
nonisolated enum DebugLog {
    #if DEBUG
    static let frames = UserDefaults.standard.bool(forKey: "TLDebugFrames")
    static let curl = UserDefaults.standard.bool(forKey: "TLDebugCurl")
    #else
    static let frames = false
    static let curl = false
    #endif
}
