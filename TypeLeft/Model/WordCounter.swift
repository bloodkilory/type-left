import Foundation

/// 字数统计：中文字符和中文标点各算一字，英文和数字按单词算，空白与英文标点不算。
nonisolated enum WordCounter {
    static func count(_ text: String) -> Int {
        var total = 0
        var inWord = false
        for character in text {
            guard let first = character.unicodeScalars.first else { continue }
            if isWordScalar(first) {
                if !inWord {
                    total += 1
                    inWord = true
                }
            } else if inWord, isJoiner(first) {
                // she's、well-known 这类算一个词
                continue
            } else {
                inWord = false
                if character.isWhitespace || character.isNewline || first.isASCII { continue }
                switch first.properties.generalCategory {
                case .format, .control, .nonspacingMark, .enclosingMark:
                    continue
                default:
                    total += 1
                }
            }
        }
        return total
    }

    private static func isWordScalar(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x30...0x39, 0x41...0x5A, 0x61...0x7A:
            return true
        case 0xC0...0x24F:
            return scalar.value != 0xD7 && scalar.value != 0xF7
        case 0x370...0x52F:
            return true
        default:
            return false
        }
    }

    private static func isJoiner(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "'" || scalar == "\u{2019}" || scalar == "-"
    }
}
