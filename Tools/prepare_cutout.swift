// 把 Flow 生成的白底实物照片抠成透明底，并裁到物体的外接框。用法：
//   swift Tools/prepare_cutout.swift Art/flow/tbar.jpg TypeLeft/Resources/Heads/tbar.png [最长边像素，默认 480] [key]
// 挂饰要加 key（去掉链环中间的白底）：
//   swift Tools/prepare_cutout.swift Art/flow/charm_bell.jpg TypeLeft/Resources/Heads/charm_bell.png 500 key
//
// 导字板原图的提示词：Studio product photograph, strict orthographic front view of one small T-shaped
// precision-machined metal part from a vintage typewriter (the type guide) ... Blackened gunmetal steel
// with a fine horizontal brushed finish, crisp narrow polished chamfers ... Pure white seamless background.

import AppKit
import Vision

guard CommandLine.arguments.count >= 3 else {
    print("用法：swift Tools/prepare_cutout.swift <原图> <输出 PNG> [最长边像素]")
    exit(1)
}
let inputURL = URL(fileURLWithPath: CommandLine.arguments[1])
let outputURL = URL(fileURLWithPath: CommandLine.arguments[2])
let longest = CommandLine.arguments.count > 3 ? Int(CommandLine.arguments[3]) ?? 480 : 480
// 第四个参数写 key：再把主体里面残留的纯白底去掉（链环中间、吊环的孔）。
// 只认三个通道都接近 255 的白，带暖色的金属高光不会被误伤。
let keyWhite = CommandLine.arguments.count > 4 && CommandLine.arguments[4] == "key"
guard let source = NSImage(contentsOf: inputURL)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
    print("读不了图片")
    exit(1)
}
let width = source.width, height = source.height

// 主体识别给出每个像素属于物体的程度
let handler = VNImageRequestHandler(cgImage: source)
let request = VNGenerateForegroundInstanceMaskRequest()
try handler.perform([request])
guard let observation = request.results?.first else {
    print("没有识别出主体")
    exit(1)
}
let buffer = try observation.generateScaledMaskForImage(forInstances: observation.allInstances, from: handler)
CVPixelBufferLockBaseAddress(buffer, .readOnly)
precondition(CVPixelBufferGetWidth(buffer) == width && CVPixelBufferGetHeight(buffer) == height)
let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
let base = CVPixelBufferGetBaseAddress(buffer)!
var mask = [Float](repeating: 0, count: width * height)
for y in 0..<height {
    let row = base.advanced(by: y * rowBytes).assumingMemoryBound(to: Float32.self)
    for x in 0..<width { mask[y * width + x] = row[x] }
}
CVPixelBufferUnlockBaseAddress(buffer, .readOnly)

var pixels = [UInt8](repeating: 0, count: width * height * 4)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let context = CGContext(
    data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

var minX = width, maxX = 0, minY = height, maxY = 0
for y in 0..<height {
    for x in 0..<width {
        // 边缘收紧一点，去掉白边
        let t = min(max((mask[y * width + x] - 0.45) / 0.45, 0), 1)
        var alpha = t * t * (3 - 2 * t)
        let i = (y * width + x) * 4
        if keyWhite {
            let darkest = Float(min(pixels[i], pixels[i + 1], pixels[i + 2]))
            alpha *= min(max((247 - darkest) / 12, 0), 1)
        }
        pixels[i] = UInt8(Float(pixels[i]) * alpha)
        pixels[i + 1] = UInt8(Float(pixels[i + 1]) * alpha)
        pixels[i + 2] = UInt8(Float(pixels[i + 2]) * alpha)
        pixels[i + 3] = UInt8(alpha * 255)
        if alpha > 0.5 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        }
    }
}
guard maxX > minX, maxY > minY, let cut = context.makeImage()?
    .cropping(to: CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)) else {
    print("抠图失败")
    exit(1)
}
let scale = min(1, CGFloat(longest) / CGFloat(max(cut.width, cut.height)))
let outWidth = Int(CGFloat(cut.width) * scale), outHeight = Int(CGFloat(cut.height) * scale)
let output = CGContext(
    data: nil, width: outWidth, height: outHeight, bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
)!
output.interpolationQuality = .high
output.draw(cut, in: CGRect(x: 0, y: 0, width: outWidth, height: outHeight))
try FileManager.default.createDirectory(at: outputURL.deletingLastPathComponent(), withIntermediateDirectories: true)
try NSBitmapImageRep(cgImage: output.makeImage()!).representation(using: .png, properties: [:])!.write(to: outputURL)
print("主体 \(cut.width)×\(cut.height)，输出 \(outWidth)×\(outHeight)：\(outputURL.path)")
