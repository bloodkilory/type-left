// 生成应用图标。用法：
//   swift Tools/make_icon.swift TypeLeft/Resources/Assets.xcassets/AppIcon.appiconset
//
// 只有三样东西：深色的底、一束从下往上打开的暖光、灯口上立着的 T 形导字板。

import AppKit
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

func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

// MARK: 版面（1024 画布）

let plate = CGRect(x: 100, y: 100, width: 824, height: 824)
let platePath = RoundedRectangle(cornerRadius: 186, style: .continuous).path(in: plate).cgPath

let lamp = CGPoint(x: 512, y: 722)          // 灯口
let strip = CGRect(x: 512 - 150, y: 708, width: 300, height: 30)
let cap = CGRect(x: 512 - 132, y: 420, width: 264, height: 62)
let stem = CGRect(x: 512 - 33, y: 470, width: 66, height: 246)

/// 底色加光：深色的底上，一束暖光从灯口向上散开。一个像素一个像素算。
func backdrop(side: Int) -> CGImage {
    let dark = (r: 30.0, g: 30.0, b: 33.0)
    let lit = (r: 250.0, g: 232.0, b: 188.0)
    let half = 56.0 * .pi / 180
    let reach = 700.0
    var data = [UInt8](repeating: 255, count: side * side * 4)
    let unit = Double(canvas) / Double(side)
    for py in 0..<side {
        for px in 0..<side {
            let x = (Double(px) + 0.5) * unit - Double(lamp.x)
            let y = Double(lamp.y) - (Double(py) + 0.5) * unit
            let distance = (x * x + y * y).squareRoot()
            var light = 0.0
            if distance < reach {
                let theta = atan2(abs(x), y)
                let edge = 1 - smoothstep(half - 0.07, half + 0.02, theta)
                let radial = 1 - smoothstep(0.30, 1.0, distance / reach)
                light = edge * radial
            }
            // 底色上亮下暗一点点，免得太平
            let shade = 1.12 - 0.3 * (Double(py) + 0.5) * unit / Double(canvas)
            let i = (py * side + px) * 4
            data[i] = UInt8(min(max(dark.r * shade + (lit.r - dark.r) * light, 0), 255))
            data[i + 1] = UInt8(min(max(dark.g * shade + (lit.g - dark.g) * light, 0), 255))
            data[i + 2] = UInt8(min(max(dark.b * shade + (lit.b - dark.b) * light, 0), 255))
        }
    }
    let provider = CGDataProvider(data: Data(data) as CFData)!
    return CGImage(
        width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
        space: sRGB, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
        provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
    )!
}

func drawIcon(side: Int) -> CGImage {
    let context = makeContext(side)
    let scale = CGFloat(side) / canvas

    // 底板的投影
    context.saveGState()
    context.setShadow(offset: CGSize(width: 0, height: -12 * scale), blur: 26 * scale, color: color(0, 0, 0, 0.36))
    context.addPath(platePath)
    context.setFillColor(color(30, 30, 33))
    context.fillPath()
    context.restoreGState()

    context.saveGState()
    context.addPath(platePath)
    context.clip()

    // 位图第一行是顶部；画布已经翻成 y 向下，这里翻回去再画
    context.saveGState()
    context.translateBy(x: 0, y: canvas)
    context.scaleBy(x: 1, y: -1)
    context.draw(backdrop(side: side), in: CGRect(x: 0, y: 0, width: canvas, height: canvas))
    context.restoreGState()

    // T 形导字板
    context.setFillColor(color(20, 19, 18))
    context.addPath(CGPath(roundedRect: cap, cornerWidth: 14, cornerHeight: 14, transform: nil))
    context.addRect(stem)
    context.fillPath()

    // 琥珀色的灯条
    let stripPath = CGPath(roundedRect: strip, cornerWidth: 15, cornerHeight: 15, transform: nil)
    context.saveGState()
    context.setShadow(offset: .zero, blur: 46 * scale, color: color(250, 170, 50, 0.9))
    context.addPath(stripPath)
    context.setFillColor(color(248, 172, 54))
    context.fillPath()
    context.restoreGState()

    context.restoreGState()
    return context.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) throws {
    guard let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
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
