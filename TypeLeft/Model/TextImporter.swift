import Foundation

/// 打开外面的 txt：识别编码、整理排版、按章节标题拆开。原文件不改，结果导入成一本新书。
nonisolated enum TextImporter {
    struct Chapter: Equatable, Sendable {
        var title: String
        var body: String
    }

    // MARK: 编码

    /// 国内的小说 txt 常见 UTF-8、GB18030（含 GBK）、UTF-16、Big5，挨个试，不接受有损转换。
    static func decode(_ data: Data) -> String? {
        if let text = String(data: data, encoding: .utf8) {
            return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
        }
        let gb18030 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
        let big5 = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue))
        var converted: NSString?
        var lossy: ObjCBool = false
        let encoding = NSString.stringEncoding(
            for: data,
            encodingOptions: [
                .suggestedEncodingsKey: [gb18030, String.Encoding.utf16.rawValue, big5],
                .useOnlySuggestedEncodingsKey: true,
                .allowLossyKey: false,
            ],
            convertedString: &converted, usedLossyConversion: &lossy
        )
        guard encoding != 0, !lossy.boolValue, let converted else { return nil }
        return converted as String
    }

    // MARK: 排版

    /// 整理正文的排版：
    /// - 统一换行，去掉行尾空白和段首的空格（缩进由应用自己显示）；
    /// - 段落之间的单个空行去掉，连续两个以上的空行当作场景间隔，留一个；
    /// - 被固定宽度硬折行的段落接回去；
    /// - 中文里的半角标点换成全角，`...` 换成 `……`，直引号换成弯引号，汉字之间多余的空格去掉。
    static func format(_ text: String) -> String {
        var lines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: lineWhitespace) }
        lines = joinHardWraps(lines)

        var result: [String] = []
        var blanks = 0
        for line in lines {
            if line.isEmpty {
                blanks += 1
                continue
            }
            if blanks >= 2, !result.isEmpty { result.append("") }
            blanks = 0
            // 章节标题里的空格要留着（“第一章 雨夜”），不做标点整理
            result.append(isHeading(line) ? line : fixPunctuation(line))
        }
        return result.joined(separator: "\n")
    }

    /// 普通空白之外，还有全角空格、不换行空格、零宽字符。
    private static let lineWhitespace = CharacterSet.whitespaces
        .union(CharacterSet(charactersIn: "\u{3000}\u{00A0}\u{FEFF}\u{200B}"))

    private static let sentenceEnd: Set<Character> = ["。", "！", "？", "…", "”", "」", "』", "）", ".", "!", "?", "\"", "：", "—", "～", "~", "】", "》"]

    /// 有些 txt 每行固定三四十个字就硬折一次。判断方法：大多数行都顶到同一个长度，而且不以句末标点结尾。
    /// 是的话，把没写完的行和下一行接起来。拿不准就不动。
    private static func joinHardWraps(_ lines: [String]) -> [String] {
        let lengths = lines.filter { !$0.isEmpty }.map(\.count)
        guard lengths.count >= 20, let longest = lengths.max(), (20...90).contains(longest) else { return lines }
        let full = lengths.filter { $0 >= longest - 2 }.count
        let unfinished = lines.filter { !$0.isEmpty && $0.count >= longest - 2 && !sentenceEnd.contains($0.last!) }.count
        guard Double(full) / Double(lengths.count) > 0.45, Double(unfinished) / Double(max(full, 1)) > 0.5 else {
            return lines
        }
        var result: [String] = []
        var pending = ""
        for line in lines {
            if line.isEmpty {
                if !pending.isEmpty { result.append(pending); pending = "" }
                result.append("")
                continue
            }
            if isHeading(line) {
                if !pending.isEmpty { result.append(pending); pending = "" }
                result.append(line)
                continue
            }
            let needsSpace = (pending.last?.isASCII ?? false) && (line.first?.isASCII ?? false)
            pending += (pending.isEmpty || !needsSpace ? "" : " ") + line
            // 没顶到头的行，就是这一段的最后一行
            if line.count < longest - 2 {
                result.append(pending)
                pending = ""
            }
        }
        if !pending.isEmpty { result.append(pending) }
        return result
    }

    private static func isCJK(_ character: Character?) -> Bool {
        guard let scalar = character?.unicodeScalars.first else { return false }
        switch scalar.value {
        case 0x3400...0x9FFF, 0xF900...0xFAFF, 0x20000...0x2FA1F, 0x3000...0x303F, 0xFF00...0xFFEF,
             0x2018...0x201D, 0x2026, 0x2014:
            return true
        default:
            return false
        }
    }

    private static let fullWidth: [Character: Character] = [
        ",": "，", "?": "？", "!": "！", ":": "：", ";": "；", "(": "（", ")": "）",
    ]

    private static func fixPunctuation(_ line: String) -> String {
        // 没有汉字的行（英文、网址、代码）原样不动
        guard line.contains(where: { isCJK($0) }) else { return line }
        var text = line
        for (from, to) in [("。。。。。。", "……"), ("。。。", "……"), ("......", "……"), ("...", "……"), ("…………", "……")] {
            text = text.replacingOccurrences(of: from, with: to)
        }

        let characters = Array(text)
        var output: [Character] = []
        output.reserveCapacity(characters.count)
        let quoteCount = characters.filter { $0 == "\"" }.count
        var quoteOpen = false
        for (i, character) in characters.enumerated() {
            let previous = output.last
            let next = i + 1 < characters.count ? characters[i + 1] : nil
            switch character {
            case " ", "\t":
                // 汉字之间的空格是多余的；汉字和英文之间的留着
                if isCJK(previous), isCJK(next) { continue }
                if previous == " " { continue }
                output.append(" ")
            case "\"" where quoteCount.isMultiple(of: 2):
                output.append(quoteOpen ? "”" : "“")
                quoteOpen.toggle()
            case ".":
                // 紧跟在汉字后面的句点才换；小数、网址、英文句子里的不动
                output.append(isCJK(previous) && !(next?.isNumber ?? false) ? "。" : ".")
            case "-" where next == "-" && isCJK(previous):
                output.append("—")
            case "-" where previous == "—" && (i > 0 && characters[i - 1] == "-"):
                output.append("—")
            default:
                if let wide = fullWidth[character], isCJK(previous) || (character == "(" && isCJK(next)) {
                    output.append(wide)
                } else {
                    output.append(character)
                }
            }
        }
        return String(output)
    }

    // MARK: 分章

    private static let headingPattern = try? NSRegularExpression(
        pattern: "^(第[0-9０-９零〇一二两三四五六七八九十百千万]+[章回节卷集部篇幕]|序章|序言|序幕|楔子|引子|前言|尾声|后记|番外|终章|[Cc]hapter\\s+[0-9IVXLC]+)([\\s:：、.．\\-—].*)?$"
    )

    static func isHeading(_ line: String) -> Bool {
        guard line.count <= 40, let headingPattern else { return false }
        let range = NSRange(line.startIndex..., in: line)
        return headingPattern.firstMatch(in: line, range: range) != nil
    }

    /// 没有任何章节标题时整篇的标题。
    static var bodyTitle: String { String(localized: "正文") }
    /// 第一个章节标题之前那段内容（简介、题记）的标题。
    static var prefaceTitle: String { String(localized: "序") }

    /// 按“第X章”“楔子”“Chapter 3”这类标题行拆成章节。一个标题都没有就整篇算一章。
    /// 第一个标题之前如果有正文（简介、题记），单独成一章。
    static func splitChapters(_ text: String, fallbackTitle: String = TextImporter.bodyTitle) -> [Chapter] {
        var chapters: [Chapter] = []
        var title: String?
        var body: [String] = []

        func close() {
            let content = body.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if let title {
                chapters.append(Chapter(title: title, body: content))
            } else if !content.isEmpty {
                chapters.append(Chapter(title: "", body: content))
            }
            body = []
        }
        for line in text.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: lineWhitespace)
            if isHeading(trimmed) {
                close()
                title = trimmed.split(whereSeparator: { $0 == " " || $0 == "\u{3000}" || $0 == "\t" }).joined(separator: " ")
            } else {
                body.append(line)
            }
        }
        close()

        if chapters.isEmpty { return [Chapter(title: fallbackTitle, body: "")] }
        // 没有标题的那一章：整篇只有它就用默认名，否则是开头的简介
        if chapters[0].title.isEmpty {
            chapters[0].title = chapters.count == 1 ? fallbackTitle : prefaceTitle
        }
        return chapters
    }

    struct Imported: Equatable, Sendable {
        /// 从正文开头认出来的书名；认不出就是 nil，调用方用文件名。
        var title: String?
        var chapters: [Chapter]
    }

    /// 一步到位：解码、整理排版、分章，并把开头的书名行认出来。读不出来返回 nil。
    static func importFile(_ data: Data) -> Imported? {
        guard let text = decode(data) else { return nil }
        // 先整理再分章：硬折行接回去之后，标题行才是独立的一行
        var chapters = splitChapters(format(text))
        let title = takeBookTitle(from: &chapters)
        return Imported(title: title, chapters: chapters)
    }

    /// 第一个章节标题之前的内容（或者没有章节标题时的开头），第一行如果是短短一行、不像句子，就是书名：
    /// 拿出来当书名，不留在正文里；书名后面要是只剩“作者：某某”这类信息行，也不单独成章。
    static func takeBookTitle(from chapters: inout [Chapter]) -> String? {
        guard let first = chapters.first, first.title == prefaceTitle || (chapters.count == 1 && first.title == bodyTitle) else {
            return nil
        }
        var lines = first.body.components(separatedBy: "\n")
        guard let head = lines.first(where: { !$0.isEmpty }), head.count <= 30, let last = head.last,
              !"。！？…，、；：,.!?;:".contains(last) else { return nil }
        // 只有一行、又没有别的章节：那是正文，不是书名
        let rest = lines.drop(while: { $0.isEmpty }).dropFirst().filter { !$0.isEmpty }
        if chapters.count == 1, rest.isEmpty { return nil }

        lines = Array(lines.drop(while: { $0.isEmpty }).dropFirst().drop(while: { $0.isEmpty }))
        let onlyCredits = rest.allSatisfy { $0.count <= 30 && ($0.hasPrefix("作者") || $0.hasPrefix("文/") || $0.hasPrefix("著")) }
        if chapters.count > 1, rest.isEmpty || onlyCredits {
            chapters.removeFirst()
        } else {
            chapters[0].body = lines.joined(separator: "\n")
        }
        return head.trimmingCharacters(in: CharacterSet(charactersIn: "《》〈〉「」『』 "))
    }
}
