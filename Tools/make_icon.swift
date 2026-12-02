// 生成应用图标。用法：
//   swift Tools/make_icon.swift TypeLeft/Resources/Assets.xcassets/AppIcon.appiconset
//
// 画面取自应用本身：深色桌面上一张纸，台灯从灯头向上照出一片暖光，
// 纸上用打字机字体打着 type left，T 形导字板停在最后一个字母后面。

import AppKit
import CoreText
import SwiftUI

let canvas: CGFloat = 1024

func color(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(r) / 255, green: CGFloat(g) / 255, blue: CGFloat(b) / 255, alpha: a)
}

let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

/// 左上角为原点、y 向下的画布。
func makeContext(_ side: Int) -> CGContext {
    let context = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: sRGB, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!
    context.translateBy(x: 0, y: CGFloat(side))
    context.scaleBy(x: CGFloat(side) / canvas, y: -CGFloat(side) / canvas)
    return context
}

func gradient(_ context: CGContext, from: CGPoint, to: CGPoint, _ stops: [(CGFloat, CGColor)]) {
    let gradient = CGGradient(colorsSpace: sRGB, colors: stops.map(\.1) as CFArray, locations: stops.map(\.0))!
    context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func roundedRect(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

/// 阴影的偏移和模糊以像素计、不受坐标变换影响，这里按 1024 画布的单位换算。
func shadow(_ context: CGContext, dy: CGFloat, blur: CGFloat, _ shadowColor: CGColor) {
    let scale = CGFloat(context.width) / canvas
    context.setShadow(offset: CGSize(width: 0, height: -dy * scale), blur: blur * scale, color: shadowColor)
}

func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: 版面（1024 画布）

let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let platePath = RoundedRectangle(cornerRadius: 186, style: .continuous).path(in: plate).cgPath

let paperRect = CGRect(x: 168, y: 206, width: 688, height: 790)
let paperRadius: CGFloat = 66
let headX: CGFloat = 512                    // 导字板和灯口的横坐标
let pill = CGRect(x: headX - 152, y: 628, width: 304, height: 128)
let railRect = CGRect(x: 40, y: pill.midY - 23, width: 944, height: 46)
let lamp = CGPoint(x: headX, y: pill.minY + 4)
let baseline: CGFloat = 532                 // 第二行字的基线
let lineGap: CGFloat = 112
let textX: CGFloat = 224
let fontSize: CGFloat = 96

var paperPath: CGPath {
    let path = CGMutablePath()
    let r = paperRadius
    path.move(to: CGPoint(x: paperRect.minX, y: paperRect.maxY))
    path.addLine(to: CGPoint(x: paperRect.minX, y: paperRect.minY + r))
    path.addArc(
        tangent1End: CGPoint(x: paperRect.minX, y: paperRect.minY),
        tangent2End: CGPoint(x: paperRect.minX + r, y: paperRect.minY), radius: r
    )
    path.addLine(to: CGPoint(x: paperRect.maxX - r, y: paperRect.minY))
    path.addArc(
        tangent1End: CGPoint(x: paperRect.maxX, y: paperRect.minY),
        tangent2End: CGPoint(x: paperRect.maxX, y: paperRect.minY + r), radius: r
    )
    path.addLine(to: CGPoint(x: paperRect.maxX, y: paperRect.maxY))
    path.closeSubpath()
    return path
}

/// 纸面：暗纸色和照亮的纸色按灯光强度混合，再加一点颗粒。一个像素一个像素算。
func paperImage(side: Int) -> CGImage {
    let dim = (r: 76.0, g: 76.0, b: 70.0)
    let lit = (r: 249.0, g: 236.0, b: 204.0)
    let half = 61.0 * .pi / 180
    let reach = 486.0
    var rng = SplitMix64(state: 0x7E57)
    var data = [UInt8](repeating: 255, count: side * side * 4)
    let unit = Double(canvas) / Double(side)
    for py in 0..<side {
        for px in 0..<side {
            let x = (Double(px) + 0.5) * unit - Double(lamp.x)
            let y = Double(lamp.y) - (Double(py) + 0.5) * unit
            let distance = (x * x + y * y).squareRoot()
            let r = distance / reach
            var light = 0.0
            if r < 1 {
                let theta = atan2(abs(x), y)
                let edge = 1 - smoothstep(half - 0.10, half + 0.03, theta)
                let radial = 1 - smoothstep(0.36, 1.0, r)
                let limb = 0.84 + 0.16 * cos(min(theta / half, 1) * .pi / 2)
                light = edge * pow(radial, 1.05) * limb
            }
            light = max(light, 0.5 * exp(-(distance * distance) / (2 * 44 * 44)))
            // 越往上越暗一点，像纸往后卷过去
            let fall = 1 - 0.22 * smoothstep(520, 206, (Double(py) + 0.5) * unit)
            let grain = Double.random(in: -1...1, using: &rng) * 3.2
            let i = (py * side + px) * 4
            data[i] = UInt8(min(max((dim.r + (lit.r - dim.r) * light) * fall + grain, 0), 255))
            data[i + 1] = UInt8(min(max((dim.g + (lit.g - dim.g) * light) * fall + grain, 0), 255))
            data[i + 2] = UInt8(min(max((dim.b + (lit.b - dim.b) * light) * fall + grain, 0), 255))
        }
    }
    let provider = CGDataProvider(data: Data(data) as CFData)!
    return CGImage(
        width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
        space: sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
    )!
}

func drawText(_ context: CGContext, _ string: String, x: CGFloat, baseline: CGFloat) {
    let font = CTFontCreateWithName("Courier-Bold" as CFString, fontSize, nil)
    let attributes: [NSAttributedString.Key: Any] = [
        .font: font,
        .foregroundColor: NSColor(srgbRed: 0.085, green: 0.078, blue: 0.068, alpha: 1),
        .kern: 1.5,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: string, attributes: attributes))
    context.saveGState()
    context.translateBy(x: x, y: baseline)
    context.scaleBy(x: 1, y: -1)
    context.textPosition = .zero
    CTLineDraw(line, context)
    context.restoreGState()
}

func textWidth(_ string: String) -> CGFloat {
    let font = CTFontCreateWithName("Courier-Bold" as CFString, fontSize, nil)
    let line = CTLineCreateWithAttributedString(
        NSAttributedString(string: string, attributes: [.font: font, .kern: 1.5])
    )
    return CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
}

func drawIcon(side: Int) -> CGImage {
    let context = makeContext(side)
    context.interpolationQuality = .high

    // 底板和它的投影
    context.saveGState()
    shadow(context, dy: 12, blur: 26, color(0, 0, 0, 0.36))
    context.addPath(platePath)
    context.setFillColor(color(24, 24, 26))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(platePath)
    context.clip()
    gradient(context, from: CGPoint(x: 0, y: plate.minY), to: CGPoint(x: 0, y: plate.maxY), [
        (0, color(42, 42, 45)), (0.5, color(28, 28, 30)), (1, color(17, 17, 18)),
    ])

    // 纸
    context.saveGState()
    shadow(context, dy: 0, blur: 34, color(0, 0, 0, 0.6))
    context.addPath(paperPath)
    context.setFillColor(color(76, 76, 70))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(paperPath)
    context.clip()
    // 位图第一行是顶部；画布已经翻成 y 向下，这里翻回去再画
    context.saveGState()
    context.translateBy(x: 0, y: canvas)
    context.scaleBy(x: 1, y: -1)
    context.draw(paperImage(side: side), in: CGRect(x: 0, y: 0, width: canvas, height: canvas))
    context.restoreGState()

    // 打出来的字（太小的尺寸上只是一团噪点，省掉）
    if side >= 64 {
        drawText(context, "type", x: textX, baseline: baseline - lineGap)
        drawText(context, "left", x: textX, baseline: baseline)
    }
    context.restoreGState()

    // 滑轨
    context.saveGState()
    shadow(context, dy: 12, blur: 20, color(0, 0, 0, 0.62))
    context.setFillColor(color(12, 12, 13))
    context.fill(railRect)
    context.restoreGState()
    context.saveGState()
    context.clip(to: railRect)
    gradient(context, from: CGPoint(x: 0, y: railRect.minY), to: CGPoint(x: 0, y: railRect.maxY), [
        (0, color(62, 62, 65)), (0.2, color(36, 36, 38)), (0.6, color(15, 15, 16)), (1, color(6, 6, 7)),
    ])
    context.setFillColor(color(255, 255, 255, 0.10))
    context.fill(CGRect(x: railRect.minX, y: railRect.minY + 2, width: railRect.width, height: 2))
    context.restoreGState()

    // T 形导字板（下端藏在灯头后面）
    let cap = CGRect(x: headX - 44, y: baseline + 16, width: 88, height: 23)
    let stem = CGRect(x: headX - 11, y: cap.maxY - 2, width: 22, height: pill.minY - cap.maxY + 16)
    context.saveGState()
    shadow(context, dy: 4, blur: 9, color(0, 0, 0, 0.5))
    context.setFillColor(color(13, 13, 14))
    context.addPath(roundedRect(cap, 4.5))
    context.addRect(stem)
    context.fillPath()
    context.restoreGState()
    context.setFillColor(color(255, 255, 255, 0.13))
    context.fill(CGRect(x: cap.minX + 3, y: cap.minY + 1.5, width: cap.width - 6, height: 2))
    context.fill(CGRect(x: stem.minX + 2.5, y: cap.maxY, width: 2.5, height: stem.height - 14))

    // 灯头
    let pillPath = roundedRect(pill, pill.height / 2)
    context.saveGState()
    shadow(context, dy: 14, blur: 26, color(0, 0, 0, 0.62))
    context.addPath(pillPath)
    context.setFillColor(color(60, 60, 56))
    context.fillPath()
    context.restoreGState()
    context.saveGState()
    context.addPath(pillPath)
    context.clip()
    gradient(context, from: CGPoint(x: 0, y: pill.minY), to: CGPoint(x: 0, y: pill.maxY), [
        (0, color(84, 84, 79)), (0.5, color(64, 64, 60)), (1, color(46, 46, 43)),
    ])
    context.addPath(roundedRect(pill.insetBy(dx: 2, dy: 2), pill.height / 2))
    context.setLineWidth(4)
    context.replacePathWithStrokedPath()
    context.clip()
    gradient(context, from: CGPoint(x: 0, y: pill.minY), to: CGPoint(x: 0, y: pill.maxY), [
        (0, color(255, 255, 255, 0.22)), (0.45, color(255, 255, 255, 0.02)), (1, color(0, 0, 0, 0.4)),
    ])
    context.restoreGState()

    // 琥珀色灯条
    let strip = roundedRect(CGRect(x: headX - 36, y: pill.minY - 4, width: 72, height: 9), 4.5)
    context.saveGState()
    shadow(context, dy: 0, blur: 22, color(250, 170, 50, 0.95))
    context.addPath(strip)
    context.setFillColor(color(250, 174, 58))
    context.fillPath()
    context.restoreGState()
    context.addPath(strip)
    context.setFillColor(color(255, 206, 120))
    context.fillPath()

    // 三个指示灯：绿、橙亮着，第三个暗
    let leds: [(CGColor, CGColor?)] = [
        (color(86, 214, 110), color(180, 244, 190)),
        (color(247, 147, 58), color(255, 208, 150)),
        (color(84, 56, 53), nil),
    ]
    for (i, led) in leds.enumerated() where side >= 32 {
        let center = CGPoint(x: pill.minX + 60 + CGFloat(i) * 44, y: pill.midY)
        context.setFillColor(color(0, 0, 0, 0.42))
        context.fillEllipse(in: CGRect(x: center.x - 16, y: center.y - 16, width: 32, height: 32))
        context.saveGState()
        if led.1 != nil { shadow(context, dy: 0, blur: 16, led.0) }
        context.setFillColor(led.0)
        context.fillEllipse(in: CGRect(x: center.x - 11.5, y: center.y - 11.5, width: 23, height: 23))
        context.restoreGState()
        if let ring = led.1 {
            context.setStrokeColor(ring)
            context.setLineWidth(2.5)
            context.strokeEllipse(in: CGRect(x: center.x - 10.5, y: center.y - 10.5, width: 21, height: 21))
        }
    }
    context.restoreGState()

    // 底板边缘的一圈细高光
    context.saveGState()
    context.addPath(platePath)
    context.clip()
    context.addPath(RoundedRectangle(cornerRadius: 184, style: .continuous).path(in: plate.insetBy(dx: 2, dy: 2)).cgPath)
    context.setLineWidth(4)
    context.replacePathWithStrokedPath()
    context.clip()
    gradient(context, from: CGPoint(x: 0, y: plate.minY), to: CGPoint(x: 0, y: plate.maxY), [
        (0, color(255, 255, 255, 0.20)), (0.35, color(255, 255, 255, 0.04)), (1, color(0, 0, 0, 0.25)),
    ])
    context.restoreGState()

    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    let rep = NSBitmapImageRep(cgImage: image)
    guard let data = rep.representation(using: .png, properties: [:]) else {
        throw CocoaError(.fileWriteUnknown)
    }
    try data.write(to: url)
}

// MARK: 输出

guard CommandLine.arguments.count > 1 else {
    print("用法：swift Tools/make_icon.swift <AppIcon.appiconset 目录>")
    exit(1)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

// "left" 后面留一个字的空，导字板正好对着下一个字的位置
assert(textX + textWidth("left") < headX - 44, "字压到导字板了")

// 每个尺寸都直接按该分辨率重画，小图比从大图缩小更清楚
let sides = [16, 32, 64, 128, 256, 512, 1024]
for side in sides {
    try writePNG(drawIcon(side: side), to: output.appendingPathComponent("icon_\(side).png"))
}

let slots: [(size: Int, scale: Int)] = [
    (16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2),
]
let images = slots.map { slot -> [String: String] in
    [
        "filename": "icon_\(slot.size * slot.scale).png",
        "idiom": "mac",
        "scale": "\(slot.scale)x",
        "size": "\(slot.size)x\(slot.size)",
    ]
}
let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
try json.write(to: output.appendingPathComponent("Contents.json"))
print("已生成 \(sides.count) 个尺寸到 \(output.path)")
