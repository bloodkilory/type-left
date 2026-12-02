import AppKit
import SwiftUI

nonisolated struct RGB: Equatable, Sendable {
    var r: Double
    var g: Double
    var b: Double

    init(_ r: Int, _ g: Int, _ b: Int) {
        self.r = Double(r) / 255
        self.g = Double(g) / 255
        self.b = Double(b) / 255
    }

    init(r: Double, g: Double, b: Double) {
        self.r = r
        self.g = g
        self.b = b
    }

    func mixed(with other: RGB, _ t: Double) -> RGB {
        RGB(r: r + (other.r - r) * t, g: g + (other.g - g) * t, b: b + (other.b - b) * t)
    }

    func cgColor(alpha: CGFloat = 1) -> CGColor {
        CGColor(srgbRed: r, green: g, blue: b, alpha: alpha)
    }

    var color: Color { Color(.sRGB, red: r, green: g, blue: b) }
    var nsColor: NSColor { NSColor(srgbRed: r, green: g, blue: b, alpha: 1) }
}

nonisolated enum Theme {
    // 桌面与纸
    static let desk = RGB(27, 27, 29)
    static let inkRGB = RGB(22, 20, 18)
    static let amberRGB = RGB(245, 166, 49)

    static var ink: NSColor { inkRGB.nsColor }
    static var amber: NSColor { amberRGB.nsColor }

    // 界面文字
    static let chromeRGB = RGB(196, 191, 177)
    static var chrome: Color { chromeRGB.color }
    static var chromeDim: Color { chromeRGB.color.opacity(0.55) }
    static var chromeFaint: Color { chromeRGB.color.opacity(0.28) }
    /// 关灯后纸面是亮的，压在纸上的控件换成深色。
    static var chromeOnLight: Color { RGB(52, 48, 42).color }
    static var panel: Color { RGB(20, 20, 21).color }
}

enum Fonts {
    static func label(_ size: CGFloat) -> Font { .custom("Songti SC", size: size) }
    static func mono(_ size: CGFloat) -> Font { .custom("Courier", size: size) }
}

/// 无底色的文字按钮：悬停才出现底色，底色左右留白对称。
/// 和上下文左对齐时，在调用处再向左平移 `inset`。
struct TextButtonStyle: ButtonStyle {
    static let inset: CGFloat = 8

    func makeBody(configuration: Configuration) -> some View {
        TextButtonBody(configuration: configuration)
    }

    private struct TextButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var isHovered = false

        var body: some View {
            configuration.label
                .padding(.horizontal, TextButtonStyle.inset)
                .padding(.vertical, 5)
                .background(
                    Color.white.opacity(configuration.isPressed ? 0.14 : (isHovered ? 0.08 : 0)),
                    in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6))
                .onHover { isHovered = $0 }
        }
    }
}
