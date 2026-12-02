// 把 Flow 生成的灯头照片处理成应用里用的贴图。用法：
//   swift Tools/prepare_head.swift Art/flow/lacquer.jpg TypeLeft/Resources/Heads/head_lacquer.png
//
// 做三件事：用系统的主体识别把物体从白底里抠出来，取它的外接框，
// 再拉伸进灯头的胶囊形（136×56 的 4 倍）并按胶囊轮廓裁掉边角。
//
// 原图在 Art/flow/，用 Google Flow（Nano Banana 2.1，横版，每组 4 张挑 1 张，下载 1K）生成。
// 提示词是同一个模板，只换中间描述材质的那一句：
//   Studio product photograph, strict orthographic front view. A single horizontal capsule-shaped
//   object (stadium shape with fully rounded semicircular ends, about 2.4 times as wide as it is tall),
//   perfectly centered and level, filling about 75% of the frame width, a smooth solid form with no lid,
//   no rim and no seam. <材质描述，例如：It is made of Chinese carved cinnabar lacquer (tihong) ...>
//   Soft even studio light from above with a gentle highlight along the top edge. Pure white seamless
//   background, no cast shadow, no text, no holes, no buttons, no stand, nothing else in the frame.

import AppKit
import Vision

let outputSize = CGSize(width: 136 * 4, height: 56 * 4)

guard CommandLine.arguments.count == 3 else {
    print("用法：swift Tools/prepare_head.swift <原图> <输出 PNG>")
    exit(1)
}
let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])

guard let source = NSImage(contentsOf: inputURL)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("读不了图片：\(inputURL.path)")
    exit(1)
}
let width = source.width
let height = source.height

/// 主体的外接框（像素，原点在左上）。优先用主体识别；失败时退回到“不是白色的像素”。
func subjectBounds() -> CGRect {
    var mask: [Bool] = []
    let handler = VNImageRequestHandler(cgImage: source)
    let request = VNGenerateForegroundInstanceMaskRequest()
    if (try? handler.perform([request])) != nil, let observation = request.results?.first,
       let buffer = try? observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler) {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        if w == width, h == height, let base = CVPixelBufferGetBaseAddress(buffer) {
            mask = [Bool](repeating: false, count: w * h)
            for y in 0..<h {
                let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float32.self)
                for x in 0..<w where row[x] > 0.5 { mask[y * w + x] = true }
            }
        }
    }
    if mask.isEmpty {
        // 退路：离纯白够远的像素算主体
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let context = CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        mask = (0..<(width * height)).map { i in
            let r = Int(pixels[i * 4]), g = Int(pixels[i * 4 + 1]), b = Int(pixels[i * 4 + 2])
            return 765 - (r + g + b) > 150 || max(r, g, b) - min(r, g, b) > 40
        }
    }
    // 按行、列的主体像素数取范围，忽略零星的噪点
    var columns = [Int](repeating: 0, count: width)
    var rows = [Int](repeating: 0, count: height)
    for y in 0..<height {
        for x in 0..<width where mask[y * width + x] {
            columns[x] += 1
            rows[y] += 1
        }
    }
    let minX = columns.firstIndex { $0 > height / 50 } ?? 0
    let maxX = columns.lastIndex { $0 > height / 50 } ?? width - 1
    let minY = rows.firstIndex { $0 > width / 50 } ?? 0
    let maxY = rows.lastIndex { $0 > width / 50 } ?? height - 1
    return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
}

let bounds = subjectBounds()
print("主体外接框：\(Int(bounds.minX)),\(Int(bounds.minY)) \(Int(bounds.width))×\(Int(bounds.height))，宽高比 \(String(format: "%.2f", bounds.width / bounds.height))")
// 往里收一点，去掉边缘的白边和投影
let inset = bounds.insetBy(dx: bounds.width * 0.012, dy: bounds.height * 0.02)
guard let cropped = source.cropping(to: inset) else {
    print("裁剪失败")
    exit(1)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: nil, width: Int(outputSize.width), height: Int(outputSize.height), bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
let rect = CGRect(origin: .zero, size: outputSize)
context.interpolationQuality = .high
context.addPath(CGPath(
    roundedRect: rect, cornerWidth: outputSize.height / 2, cornerHeight: outputSize.height / 2, transform: nil
))
context.clip()
context.draw(cropped, in: rect)

guard let result = context.makeImage(),
      let data = NSBitmapImageRep(cgImage: result).representation(using: .png, properties: [:]) else {
    print("输出失败")
    exit(1)
}
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try data.write(to: outputURL)
print("已写入 \(outputURL.path)")
