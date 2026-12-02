import AVFoundation

/// 打字声。声音全部现场合成，不带音频文件。
final class TypeSounds {
    nonisolated enum Kind: Hashable, Sendable {
        case key
        case space
        case backspace
        case carriageReturn
    }

    var isEnabled = true

    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var buffers: [Kind: [AVAudioPCMBuffer]] = [:]
    private var nextPlayer = 0
    private var variant = 0
    private var isPrepared = false
    private var hasFailed = false

    func warmUp() {
        guard isEnabled else { return }
        _ = prepare()
    }

    func play(_ kind: Kind) {
        guard isEnabled, prepare(), let options = buffers[kind], !options.isEmpty else { return }
        variant &+= 1
        let player = players[nextPlayer]
        nextPlayer = (nextPlayer + 1) % players.count
        player.scheduleBuffer(options[variant % options.count], at: nil, options: .interrupts, completionHandler: nil)
        if !player.isPlaying { player.play() }
    }

    /// 第一次出声前才启动音频引擎；没有输出设备时安静地放弃。
    private func prepare() -> Bool {
        if hasFailed { return false }
        if !isPrepared {
            guard let format = AVAudioFormat(standardFormatWithSampleRate: Synth.sampleRate, channels: 1) else {
                hasFailed = true
                return false
            }
            buffers = Synth.makeAll(format: format)
            for _ in 0..<4 {
                let player = AVAudioPlayerNode()
                engine.attach(player)
                engine.connect(player, to: engine.mainMixerNode, format: format)
                players.append(player)
            }
            engine.mainMixerNode.outputVolume = 0.5
            isPrepared = true
        }
        if !engine.isRunning {
            do {
                try engine.start()
            } catch {
                hasFailed = true
                return false
            }
        }
        return true
    }
}

private nonisolated enum Synth {
    static let sampleRate = 44_100.0

    static func makeAll(format: AVAudioFormat) -> [TypeSounds.Kind: [AVAudioPCMBuffer]] {
        var result: [TypeSounds.Kind: [AVAudioPCMBuffer]] = [:]
        // 几个音色略有差别的键声轮着用，听起来不呆板
        result[.key] = (0..<6).compactMap { i in
            buffer(clack(seed: UInt64(11 + i * 7), pitch: 0.92 + Double(i) * 0.035, gain: 0.55), format: format)
        }
        result[.space] = [buffer(thud(seed: 91, gain: 0.5), format: format)].compactMap { $0 }
        result[.backspace] = [buffer(clack(seed: 57, pitch: 0.72, gain: 0.32), format: format)].compactMap { $0 }
        result[.carriageReturn] = [buffer(carriageReturn(seed: 133), format: format)].compactMap { $0 }
        return result
    }

    /// 字锤敲在纸上：一下很短的噪声、一点金属余音、机身的低频。
    static func clack(seed: UInt64, pitch: Double, gain: Double) -> [Float] {
        var rng = SplitMix64(state: seed)
        let count = Int(sampleRate * 0.09)
        var samples = [Float](repeating: 0, count: count)
        var previous = 0.0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let white = Double.random(in: -1...1, using: &rng)
            let bright = white - previous * 0.6
            previous = white
            var s = bright * exp(-t / 0.0022) * 0.75
            s += sin(2 * .pi * 1750 * pitch * t) * exp(-t / 0.007) * 0.30
            s += sin(2 * .pi * 3900 * pitch * t) * exp(-t / 0.0035) * 0.16
            s += sin(2 * .pi * 152 * pitch * t) * exp(-t / 0.022) * 0.55
            let rebound = t - 0.014
            if rebound > 0 { s += bright * exp(-rebound / 0.003) * 0.18 }
            samples[i] = Float(tanh(s * gain))
        }
        return faded(samples)
    }

    /// 空格杆：更闷、更低。
    static func thud(seed: UInt64, gain: Double) -> [Float] {
        var rng = SplitMix64(state: seed)
        let count = Int(sampleRate * 0.12)
        var samples = [Float](repeating: 0, count: count)
        var smooth = 0.0
        for i in 0..<count {
            let t = Double(i) / sampleRate
            smooth += (Double.random(in: -1...1, using: &rng) - smooth) * 0.25
            var s = smooth * exp(-t / 0.005) * 0.9
            s += sin(2 * .pi * 108 * t) * exp(-t / 0.03) * 0.8
            s += sin(2 * .pi * 760 * t) * exp(-t / 0.008) * 0.12
            samples[i] = Float(tanh(s * gain))
        }
        return faded(samples)
    }

    /// 回车：一声轻铃，接着滑架棘轮的一串细响，最后落位。
    static func carriageReturn(seed: UInt64) -> [Float] {
        var rng = SplitMix64(state: seed)
        let count = Int(sampleRate * 0.5)
        var samples = [Float](repeating: 0, count: count)
        let ticks = (0..<11).map { 0.05 + Double($0) * 0.013 }
        for i in 0..<count {
            let t = Double(i) / sampleRate
            let white = Double.random(in: -1...1, using: &rng)
            var s = sin(2 * .pi * 2093 * t) * exp(-t / 0.16) * 0.10
            s += sin(2 * .pi * 4210 * t) * exp(-t / 0.09) * 0.045
            for tick in ticks where t >= tick {
                s += white * exp(-(t - tick) / 0.0012) * 0.2
            }
            let land = t - 0.2
            if land > 0 {
                s += white * exp(-land / 0.003) * 0.3
                s += sin(2 * .pi * 118 * land) * exp(-land / 0.028) * 0.5
            }
            samples[i] = Float(tanh(s * 0.7))
        }
        return faded(samples)
    }

    /// 末尾两毫秒淡出，避免截断的爆音。
    private static func faded(_ samples: [Float]) -> [Float] {
        var samples = samples
        let tail = min(samples.count, Int(sampleRate * 0.002))
        for i in 0..<tail {
            samples[samples.count - 1 - i] *= Float(i) / Float(tail)
        }
        return samples
    }

    private static func buffer(_ samples: [Float], format: AVAudioFormat) -> AVAudioPCMBuffer? {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channels = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { source in
            if let base = source.baseAddress {
                channels[0].update(from: base, count: samples.count)
            }
        }
        return buffer
    }
}
