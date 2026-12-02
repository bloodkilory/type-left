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
