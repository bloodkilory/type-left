// 把 Flow 生成的纸张照片处理成可以平铺的“纸面细节”贴图。用法：
//   swift Tools/prepare_paper.swift Art/flow/paper.jpg TypeLeft/Resources/Paper/paper_grain.png
//
// 纸有五种颜色、还分白天黑夜，所以不直接用照片的颜色，只取它的明暗起伏：
// 比周围暗的地方存成半透明的黑，亮的地方存成半透明的白，盖在任何纸色上都成立。
// 原图提示词：Flat top-down macro scan of a sheet of high-quality uncoated cream-white cotton rag
// typewriter paper, the paper surface fills the entire frame edge to edge. Perfectly even, shadowless
// scanner lighting. Subtle natural paper tooth and fine fibres, a faint soft mottling and a few tiny
// darker flecks, uniform tone ... no vignette ... No folds, no creases, no stains, no paper edges, no text.

import AppKit

guard CommandLine.arguments.count == 3 else {
    print("用法：swift Tools/prepare_paper.swift <原图> <输出 PNG>")
    exit(1)
}
let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
guard let source = NSImage(contentsOf: inputURL)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("读不了图片")
    exit(1)
}

let tile = 704          // 输出的边长（像素），按 2 倍屏是 352 点
let band = 48           // 用来和对边交叠、消掉接缝的宽度
let side = tile + band  // 从原图中间取这么大一块

// 取中间一块的灰度
let width = source.width, height = source.height
precondition(width >= side && height >= side, "原图太小")
var gray = [UInt8](repeating: 0, count: width * height)
let grayContext = CGContext(
    data: &gray, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
    space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
)!
grayContext.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
let originX = (width - side) / 2, originY = (height - side) / 2
var value = [Double](repeating: 0, count: side * side)
for y in 0..<side {
    for x in 0..<side {
        value[y * side + x] = Double(gray[(originY + y) * width + originX + x])
    }
}

// 减去大范围的平均亮度（积分图做方框模糊），只留细节，顺便去掉照片里的明暗不均
let radius = 40
var integral = [Double](repeating: 0, count: (side + 1) * (side + 1))
for y in 0..<side {
    var row = 0.0
    for x in 0..<side {
        row += value[y * side + x]
        integral[(y + 1) * (side + 1) + x + 1] = integral[y * (side + 1) + x + 1] + row
    }
}
var detail = [Double](repeating: 0, count: side * side)
for y in 0..<side {
    for x in 0..<side {
        let x0 = max(x - radius, 0), x1 = min(x + radius + 1, side)
        let y0 = max(y - radius, 0), y1 = min(y + radius + 1, side)
        let sum = integral[y1 * (side + 1) + x1] - integral[y0 * (side + 1) + x1]
            - integral[y1 * (side + 1) + x0] + integral[y0 * (side + 1) + x0]
        detail[y * side + x] = value[y * side + x] - sum / Double((x1 - x0) * (y1 - y0))
    }
}

// 左边、上边各一条和越过对边的那一条交叠，平铺时就接得上
func sample(_ x: Int, _ y: Int) -> Double {
    var v = detail[y * side + x]
    if x < band {
        let t = Double(x) / Double(band)
        v = v * t + detail[y * side + x + tile] * (1 - t)
    }
    return v
}
var seamless = [Double](repeating: 0, count: tile * tile)
for y in 0..<tile {
    for x in 0..<tile {
        var v = sample(x, y)
        if y < band {
            let t = Double(y) / Double(band)
            v = v * t + sample(x, y + tile) * (1 - t)
        }
        seamless[y * tile + x] = v
    }
}

// 归一化到一个克制的强度
let mean = seamless.reduce(0, +) / Double(seamless.count)
let deviation = (seamless.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(seamless.count)).squareRoot()
let gain = 0.042 / max(deviation, 0.001)
print("原图细节的标准差 \(String(format: "%.2f", deviation))（0–255），增益 \(String(format: "%.4f", gain))")
var rgba = [UInt8](repeating: 0, count: tile * tile * 4)
for i in 0..<(tile * tile) {
    let d = (seamless[i] - mean) * gain
    let alpha = min(abs(d), 0.22) * (d < 0 ? 1 : 0.7)
    let white = d < 0 ? 0.0 : 1.0
    rgba[i * 4] = UInt8(white * alpha * 255)
    rgba[i * 4 + 1] = UInt8(white * alpha * 255)
    rgba[i * 4 + 2] = UInt8(white * alpha * 255)
    rgba[i * 4 + 3] = UInt8(alpha * 255)
}
let provider = CGDataProvider(data: Data(rgba) as CFData)!
let image = CGImage(
    width: tile, height: tile, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: tile * 4,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
    provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
)!
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: outputURL)
print("已写入 \(outputURL.path)")
