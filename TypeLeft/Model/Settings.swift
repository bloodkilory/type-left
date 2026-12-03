import AppKit

// 这里的设置都存在偏好里。解码一律按字段宽松处理：缺字段或遇到不认识的值就用默认值，
// 以后加字段不会把用户已有的设置整个冲掉。

/// 台灯的三个滑杆，以及白天 / 黑夜。
nonisolated struct LampSettings: Codable, Equatable, Sendable {
    /// 黑夜模式：纸面是暗的，台灯亮着。关掉就是白天，整张纸均匀明亮。
    var isOn = true
    /// 灯光强度，0...10。
    var level = 7
    /// 扩散角度（度），82...182，每格 10°。
    var spread = 132.0
    /// 照射范围，0.4...2.4，每格 0.2；1.0 约照到灯上方四成的位置。
    var range = 1.2

    static let steps = 10
    static let spreadMin = 82.0
    static let spreadStep = 10.0
    static let rangeMin = 0.4
    static let rangeStep = 0.2

    init(isOn: Bool = true, level: Int = 7, spread: Double = 132, range: Double = 1.2) {
        self.isOn = isOn
        self.level = level
        self.spread = spread
        self.range = range
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        isOn = (try? values.decode(Bool.self, forKey: .isOn)) ?? true
        level = min(max((try? values.decode(Int.self, forKey: .level)) ?? 7, 0), Self.steps)
        spread = (try? values.decode(Double.self, forKey: .spread)) ?? 132
        range = (try? values.decode(Double.self, forKey: .range)) ?? 1.2
    }

    var levelName: String {
        level <= 3 ? String(localized: "弱") : (level <= 7 ? String(localized: "中") : String(localized: "强"))
    }

    var spreadIndex: Int {
        get { Int(((spread - Self.spreadMin) / Self.spreadStep).rounded()) }
        set { spread = Self.spreadMin + Double(newValue) * Self.spreadStep }
    }

    var rangeIndex: Int {
        get { Int(((range - Self.rangeMin) / Self.rangeStep).rounded()) }
        set { range = Self.rangeMin + Double(newValue) * Self.rangeStep }
    }

    var rangePercent: Int { Int((range * 100).rounded()) }
}

nonisolated enum FontChoice: String, CaseIterable, Identifiable, Codable, Sendable {
    case typewriter
    case american
    case songti

    var id: String { rawValue }

    var title: String {
        switch self {
        case .typewriter: String(localized: "打字机")
        case .american: String(localized: "美式打字机")
        case .songti: String(localized: "宋体")
        }
    }

    var family: String {
        switch self {
        case .typewriter: "Courier"
        case .american: "American Typewriter"
        case .songti: "Songti SC"
        }
    }
}

/// 正文排版：字体、字号、段首缩进。
nonisolated struct Typography: Codable, Equatable, Sendable {
    var font = FontChoice.typewriter
    var size = 20.0
    var indentFirstLine = true

    static let sizeRange = 14.0...32.0
    static let defaultSize = 20.0

    init(font: FontChoice = .typewriter, size: Double = Typography.defaultSize, indentFirstLine: Bool = true) {
        self.font = font
        self.size = size
        self.indentFirstLine = indentFirstLine
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        font = (try? values.decode(FontChoice.self, forKey: .font)) ?? .typewriter
        let decoded = (try? values.decode(Double.self, forKey: .size)) ?? Self.defaultSize
        size = min(max(decoded, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        indentFirstLine = (try? values.decode(Bool.self, forKey: .indentFirstLine)) ?? true
    }

    var lineHeight: CGFloat { (size * 1.7).rounded() }
    /// 行顶到基线的距离。每行都用同一个值，中文行和英文行的行距才一致。
    var baselineOffset: CGFloat { lineHeight - (size * 0.36).rounded() }
    var indent: CGFloat { indentFirstLine ? size * 2 : 0 }

    /// 西文用所选字体，中文落到宋体。
    func nsFont(size overrideSize: CGFloat? = nil) -> NSFont {
        let pointSize = overrideSize ?? size
        let cjk = NSFontDescriptor(fontAttributes: [.family: "Songti SC"])
        let descriptor = NSFontDescriptor(fontAttributes: [.family: font.family, .cascadeList: [cjk]])
        return NSFont(descriptor: descriptor, size: pointSize)
            ?? .monospacedSystemFont(ofSize: pointSize, weight: .regular)
    }

    func paragraphStyle() -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.firstLineHeadIndent = indent
        return style
    }

    func attributes() -> [NSAttributedString.Key: Any] {
        [
            .font: nsFont(),
            .paragraphStyle: paragraphStyle(),
            .foregroundColor: Theme.ink,
            // 负的描边宽度是“填充加描边”，让笔画像油墨洇开一点
            .strokeColor: Theme.ink,
            .strokeWidth: NSNumber(value: -1.6),
        ]
    }
}

// MARK: 外观：灯头材质、挂饰、纸张

/// 灯头的材质。花纹都是代码画的，见 `HeadArt`。
nonisolated enum HeadMaterial: String, CaseIterable, Identifiable, Codable, Sendable {
    case ink
    case celadon
    case lacquer
    case porcelain
    case walnut
    case brass
    case bamboo
    case moonwhite
    // 下面几种是 EDC 圈里常见的材质
    case micarta
    case ultem
    case zircuti
    case timascus
    case superconductor

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ink: String(localized: "墨黑")
        case .celadon: String(localized: "青瓷")
        case .lacquer: String(localized: "朱漆")
        case .porcelain: String(localized: "青花")
        case .walnut: String(localized: "胡桃木")
        case .brass: String(localized: "黄铜")
        case .bamboo: String(localized: "竹编")
        case .moonwhite: String(localized: "月白")
        case .micarta: String(localized: "西屋卡塔米")
        case .ultem: "PEI"
        case .zircuti: String(localized: "锆马")
        case .timascus: String(localized: "钛马")
        case .superconductor: String(localized: "超导")
        }
    }

    /// 半透明的材质，能看到里面穿过去的滑轨。
    var isTranslucent: Bool { self == .ultem }
}

/// 挂在滑轨上的小挂饰。
nonisolated enum Charm: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case tassel
    case bell
    case ginkgo
    case moon

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "不挂")
        case .tassel: String(localized: "流苏")
        case .bell: String(localized: "铜铃")
        case .ginkgo: String(localized: "银杏叶")
        case .moon: String(localized: "月牙")
        }
    }
}

/// 纸的颜色。`day` 是白天整张纸的颜色，黑夜里的暗处和被灯照亮处由它推出来。
nonisolated enum PaperTone: String, CaseIterable, Identifiable, Codable, Sendable {
    case cream
    case white
    case green
    case pink
    case kraft

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cream: String(localized: "米白")
        case .white: String(localized: "素白")
        case .green: String(localized: "豆青")
        case .pink: String(localized: "藕粉")
        case .kraft: String(localized: "牛皮纸")
        }
    }

    var day: RGB {
        switch self {
        case .cream: RGB(231, 224, 206)
        case .white: RGB(227, 227, 223)
        case .green: RGB(213, 225, 203)
        case .pink: RGB(235, 214, 209)
        case .kraft: RGB(206, 182, 146)
        }
    }

    /// 灯光是暖色的，照亮处比白天偏黄一点。
    var lit: RGB {
        let d = day
        return RGB(r: min(d.r * 1.02, 1), g: d.g * 0.965, b: d.b * 0.885)
    }

    var litHot: RGB { lit.mixed(with: RGB(255, 250, 236), 0.45) }

    var dim: RGB {
        let d = day
        return RGB(r: d.r * 0.325, g: d.g * 0.33, b: d.b * 0.33)
    }
}

nonisolated struct Appearance: Codable, Equatable, Sendable {
    var material = HeadMaterial.ink
    var charm = Charm.none
    var paper = PaperTone.cream

    init(material: HeadMaterial = .ink, charm: Charm = .none, paper: PaperTone = .cream) {
        self.material = material
        self.charm = charm
        self.paper = paper
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        material = (try? values.decode(HeadMaterial.self, forKey: .material)) ?? .ink
        charm = (try? values.decode(Charm.self, forKey: .charm)) ?? .none
        paper = (try? values.decode(PaperTone.self, forKey: .paper)) ?? .cream
    }
}
