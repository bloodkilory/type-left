import Foundation
import Testing
@testable import TypeLeft

@MainActor
struct LibraryStoreTests {
    private func makeRoot() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("TypeLeftTests-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func 章节正文写入后原样读回() throws {
        let store = LibraryStore(root: makeRoot(), movesDeletedToTrash: false)
        let book = UUID(), chapter = UUID()
        let text = "雨是后半夜落下来的。\n\nThe carriage slid back.\n"
        try store.writeChapter(text, book: book, chapter: chapter)
        #expect(try store.readChapter(book: book, chapter: chapter) == text)
        #expect(try store.readChapter(book: book, chapter: UUID()) == "")
    }

    @Test func 当天第一次覆盖前留一份旧稿() throws {
        let store = LibraryStore(root: makeRoot(), movesDeletedToTrash: false)
        let book = UUID(), chapter = UUID()
        try store.writeChapter("第一稿", book: book, chapter: chapter)
        try store.writeChapter("第二稿", book: book, chapter: chapter)
        try store.writeChapter("第三稿", book: book, chapter: chapter)
        let snapshots = try FileManager.default.contentsOfDirectory(
            at: store.historyDir(book: book, chapter: chapter), includingPropertiesForKeys: nil
        )
        #expect(snapshots.count == 1)
        #expect(try String(contentsOf: snapshots[0], encoding: .utf8) == "第一稿")
        #expect(try store.readChapter(book: book, chapter: chapter) == "第三稿")
    }

    @Test func 书按索引顺序读回() throws {
        let store = LibraryStore(root: makeRoot(), movesDeletedToTrash: false)
        let now = Date()
        let first = Book(id: UUID(), title: "甲", chapters: [], createdAt: now)
        let second = Book(id: UUID(), title: "乙", chapters: [], createdAt: now.addingTimeInterval(1))
        try store.save(first)
        try store.save(second)
        try store.saveIndex(LibraryIndex(bookOrder: [second.id, first.id], lastBookID: first.id))
        #expect(store.loadBooks().map(\.title) == ["乙", "甲"])
        #expect(store.loadIndex().lastBookID == first.id)
    }

    @Test func 编辑后重新打开还在() throws {
        let root = makeRoot()
        let model = AppModel(root: root)
        model.noteEdited("渡口的风很大。")
        #expect(model.isDirty)
        #expect(model.flushSave())
        #expect(!model.isDirty)

        model.addChapter()
        model.noteEdited("第二章的第一句。")
        model.flushSave()

        let reopened = AppModel(root: root)
        #expect(reopened.books.count == 1)
        #expect(reopened.currentBook?.chapters.map(\.count) == [7, 8])
        #expect(reopened.loadedText == "第二章的第一句。")
        reopened.stepChapter(-1)
        #expect(reopened.loadedText == "渡口的风很大。")
    }

    @Test func 切换章节前先保存() throws {
        let root = makeRoot()
        let model = AppModel(root: root)
        let firstID = try #require(model.currentChapterID)
        model.noteEdited("还没来得及自动保存的一句。")
        model.addChapter()
        #expect(model.currentChapterID != firstID)
        model.selectChapter(firstID)
        #expect(model.loadedText == "还没来得及自动保存的一句。")
    }

    @Test func 导出全书包含各章标题和正文() throws {
        let root = makeRoot()
        let model = AppModel(root: root)
        model.noteEdited("甲章正文")
        model.addChapter()
        model.noteEdited("乙章正文")
        model.flushSave()
        let book = try #require(model.currentBook)
        let text = try model.store.exportText(for: book)
        // 默认书名、章节名随界面语言变
        let expected = "\(AppModel.untitledBookTitle)\n\n\(AppModel.chapterTitle(1))\n\n甲章正文\n\n\n\(AppModel.chapterTitle(2))\n\n乙章正文\n"
        #expect(text == expected)
    }
}

@MainActor
struct ImportTests {
    @Test func 导入txt成为一本新书() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("TypeLeftTests-\(UUID().uuidString)", isDirectory: true)
        let file = root.appendingPathComponent("渡口.txt")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try "第一章 雨夜\n　　雨是后半夜落下来的。\n\n第二章 渡口\n　　船到岸了。".write(to: file, atomically: true, encoding: .utf8)

        let model = AppModel(root: root.appendingPathComponent("library", isDirectory: true))
        model.importTextFiles([file])
        let book = try #require(model.currentBook)
        #expect(book.title == "渡口")
        #expect(book.chapters.map(\.title) == ["第一章 雨夜", "第二章 渡口"])
        #expect(book.chapters.map(\.count) == [10, 5])
        #expect(model.loadedText == "雨是后半夜落下来的。")
        #expect(model.books.count == 2)
        // 原文件没有被改动
        #expect(try String(contentsOf: file, encoding: .utf8).hasPrefix("第一章 雨夜\n　　雨"))
    }
}
