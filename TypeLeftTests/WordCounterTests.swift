import Foundation
import Testing
@testable import TypeLeft

struct WordCounterTests {
    @Test func 中文按字和标点计数() {
        #expect(WordCounter.count("你好，世界！") == 6)
        #expect(WordCounter.count("“写到哪儿了？”她问自己。") == 13)
    }

    @Test func 英文按单词计数() {
        #expect(WordCounter.count("My sorrow,when she's here with me") == 7)
        #expect(WordCounter.count("a well-known typewriter.") == 3)
    }

    @Test func 中英混排() {
        #expect(WordCounter.count("他说 Hello world。") == 5)
        #expect(WordCounter.count("第3章 iPhone 15") == 5)
    }

    @Test func 空白和换行不计() {
        #expect(WordCounter.count("") == 0)
        #expect(WordCounter.count("  \n\n\t　") == 0)
        #expect(WordCounter.count("雨\n\n夜") == 2)
    }
}

struct TextImporterTests {
    @Test func 去掉段首空格和段间空行() {
        let source = "　　第一段。\r\n\r\n    第二段，带半角缩进。\r\n\r\n\r\n\r\n场景换了。  "
        #expect(TextImporter.format(source) == "第一段。\n第二段，带半角缩进。\n\n场景换了。")
    }

    @Test func 中文里的半角标点换成全角() {
        #expect(TextImporter.format("他说:\"你来了?\"我点头,没说话...") == "他说：“你来了？”我点头，没说话……")
        #expect(TextImporter.format("天 黑 了") == "天黑了")
        #expect(TextImporter.format("她--转过身.") == "她——转过身。")
    }

    @Test func 英文和数字不动() {
        #expect(TextImporter.format("Hello, world. It's 3.14!") == "Hello, world. It's 3.14!")
        #expect(TextImporter.format("版本 2.0 发布，见 a.com.") == "版本 2.0 发布，见 a.com.")
    }

    @Test func 硬折行接回去() {
        let wrapped = (0..<12).map { _ in
            "雨是后半夜落下来的阿榆醒的时候檐下那盏灯\n还亮着光晕里有细细的水线一根一根往下坠落\n到地上。"
        }.joined(separator: "\n")
        let lines = TextImporter.format(wrapped).components(separatedBy: "\n")
        #expect(lines.count == 12)
        #expect(lines[0] == "雨是后半夜落下来的阿榆醒的时候檐下那盏灯还亮着光晕里有细细的水线一根一根往下坠落到地上。")
    }

    @Test func 按标题拆章() {
        let text = "简介：一个雨夜的故事。\n\n第一章 雨夜\n　　雨是后半夜落下来的。\n\n第二章　渡口\n　　船到岸了。\n楔子\n很多年以后。"
        let chapters = TextImporter.splitChapters(TextImporter.format(text))
        #expect(chapters.map(\.title) == [TextImporter.prefaceTitle, "第一章 雨夜", "第二章 渡口", "楔子"])
        #expect(chapters[1].body == "雨是后半夜落下来的。")
        #expect(chapters[3].body == "很多年以后。")
    }

    @Test func 没有标题就整篇一章() {
        let chapters = TextImporter.splitChapters("只有一段话。")
        #expect(chapters == [TextImporter.Chapter(title: TextImporter.bodyTitle, body: "只有一段话。")])
    }

    @Test func 识别GB18030编码() throws {
        let gb18030 = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        ))
        let data = try #require("第一章 雨夜\r\n　　雨是后半夜落下来的。".data(using: gb18030))
        let imported = try #require(TextImporter.importFile(data))
        #expect(imported.title == nil)
        #expect(imported.chapters == [TextImporter.Chapter(title: "第一章 雨夜", body: "雨是后半夜落下来的。")])
    }

    @Test func 开头的一行短标题当书名不当序() throws {
        let data = Data("栖云温泉宾馆\n\n第一章　两两同屋\n\n我们一行五人，走哀牢山腹地一条五天的重装穿越线。\n\n领队老秦，重装老炮儿。".utf8)
        let imported = try #require(TextImporter.importFile(data))
        #expect(imported.title == "栖云温泉宾馆")
        #expect(imported.chapters.map(\.title) == ["第一章 两两同屋"])
        #expect(imported.chapters[0].body == "我们一行五人，走哀牢山腹地一条五天的重装穿越线。\n领队老秦，重装老炮儿。")
    }

    @Test func 书名后面只有作者也不成章() throws {
        let imported = try #require(TextImporter.importFile(Data("《渡口旧事》\n作者：佚名\n\n第一章 雨夜\n雨落下来。".utf8)))
        #expect(imported.title == "渡口旧事")
        #expect(imported.chapters.map(\.title) == ["第一章 雨夜"])
    }

    @Test func 书名后面有简介就留作序() throws {
        let imported = try #require(TextImporter.importFile(Data("渡口旧事\n这是一个关于雨夜和一封没寄出的信的故事。\n第一章 雨夜\n雨落下来。".utf8)))
        #expect(imported.title == "渡口旧事")
        #expect(imported.chapters.map(\.title) == [TextImporter.prefaceTitle, "第一章 雨夜"])
        #expect(imported.chapters[0].body == "这是一个关于雨夜和一封没寄出的信的故事。")
    }

    @Test func 开头就是句子的不当书名() throws {
        let imported = try #require(TextImporter.importFile(Data("那年冬天特别冷。\n第一章 雨夜\n雨落下来。".utf8)))
        #expect(imported.title == nil)
        #expect(imported.chapters.map(\.title) == [TextImporter.prefaceTitle, "第一章 雨夜"])
    }
}

struct LocalizationTests {
    private let english = Locale(identifier: "en")

    /// 不看当前系统语言，直接按英文查译文，确认翻译没缺、单复数对。
    private func inEnglish(_ key: String.LocalizationValue) -> String {
        let bundleURL = Bundle.main.url(forResource: "en", withExtension: "lproj") ?? Bundle.main.bundleURL
        return String(localized: LocalizedStringResource(key, locale: english, bundle: .atURL(bundleURL)))
    }

    @Test func 默认书名和章节名有英文() {
        #expect(inEnglish("未命名小说") == "Untitled Novel")
        #expect(inEnglish("第\(2)章") == "Chapter 2")
        #expect(inEnglish("序") == "Preface")
        #expect(inEnglish("正文") == "Text")
    }

    @Test func 英文分单复数() {
        #expect(inEnglish("\(1) 章") == "1 chapter")
        #expect(inEnglish("\(3) 章") == "3 chapters")
        #expect(inEnglish("\(1) 字") == "1 word")
        #expect(inEnglish("\(12345) 字") == "12,345 words")
        #expect(inEnglish("unit.word.one") == "word")
        #expect(inEnglish("字") == "words")
    }

    @Test func 出错提示能拼成英文句子() {
        let action = inEnglish("保存「\("第一章")」")
        #expect(inEnglish("\(action)时出错：\("disk full")") == "Couldn't save “第一章”: disk full")
    }
}
