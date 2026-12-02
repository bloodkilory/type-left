import Foundation

nonisolated struct ChapterMeta: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var count: Int
    var updatedAt: Date
}

nonisolated struct Book: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var chapters: [ChapterMeta]
    var createdAt: Date
    var lastChapterID: UUID?

    var totalCount: Int { chapters.reduce(0) { $0 + $1.count } }
}

nonisolated struct LibraryIndex: Codable, Equatable, Sendable {
    var bookOrder: [UUID] = []
    var lastBookID: UUID?
}

/// 书稿在磁盘上的读写。每章一个纯文本文件，每本书一份 book.json：
///
///     <root>/library.json
///     <root>/books/<书 ID>/book.json
///     <root>/books/<书 ID>/chapters/<章 ID>.txt
///     <root>/books/<书 ID>/history/<章 ID>/<日期>.txt   当天第一次保存前的旧稿
nonisolated struct LibraryStore: Sendable {
    let root: URL
    /// 删除时移到废纸篓；测试里关掉，直接删除。
    var movesDeletedToTrash = true

    init(root: URL, movesDeletedToTrash: Bool = true) {
        self.root = root
        self.movesDeletedToTrash = movesDeletedToTrash
    }

    static var defaultRoot: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TypeLeft", isDirectory: true)
    }

    // MARK: 路径

    var booksDir: URL { root.appendingPathComponent("books", isDirectory: true) }
    var indexURL: URL { root.appendingPathComponent("library.json") }

    func bookDir(_ id: UUID) -> URL {
        booksDir.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    func bookURL(_ id: UUID) -> URL {
        bookDir(id).appendingPathComponent("book.json")
    }

    func chapterURL(book: UUID, chapter: UUID) -> URL {
        bookDir(book)
            .appendingPathComponent("chapters", isDirectory: true)
            .appendingPathComponent("\(chapter.uuidString).txt")
    }

    func historyDir(book: UUID, chapter: UUID) -> URL {
        bookDir(book)
            .appendingPathComponent("history", isDirectory: true)
            .appendingPathComponent(chapter.uuidString, isDirectory: true)
    }

    // MARK: 书与索引

    func loadIndex() -> LibraryIndex {
        guard let data = try? Data(contentsOf: indexURL),
              let index = try? Self.decoder.decode(LibraryIndex.self, from: data) else {
            return LibraryIndex()
        }
        return index
    }

    func saveIndex(_ index: LibraryIndex) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Self.encoder.encode(index).write(to: indexURL, options: .atomic)
    }

    /// 按索引里的顺序返回所有书；索引丢失或不全时，剩下的按创建时间排在后面。
    func loadBooks() -> [Book] {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(at: booksDir, includingPropertiesForKeys: nil) else {
            return []
        }
        var found: [UUID: Book] = [:]
        for dir in dirs {
            let url = dir.appendingPathComponent("book.json")
            guard let data = try? Data(contentsOf: url),
                  let book = try? Self.decoder.decode(Book.self, from: data) else { continue }
            found[book.id] = book
        }
        var ordered = loadIndex().bookOrder.compactMap { found.removeValue(forKey: $0) }
        ordered += found.values.sorted { $0.createdAt < $1.createdAt }
        return ordered
    }

    func save(_ book: Book) throws {
        try FileManager.default.createDirectory(at: bookDir(book.id), withIntermediateDirectories: true)
        try Self.encoder.encode(book).write(to: bookURL(book.id), options: .atomic)
    }

    // MARK: 章节正文

    /// 文件不存在时返回空字符串；其他读取错误抛出，避免把读不出来的旧稿当成空稿覆盖掉。
    func readChapter(book: UUID, chapter: UUID) throws -> String {
        let url = chapterURL(book: book, chapter: chapter)
        guard FileManager.default.fileExists(atPath: url.path) else { return "" }
        return try String(contentsOf: url, encoding: .utf8)
    }

    func writeChapter(_ text: String, book: UUID, chapter: UUID, now: Date = Date()) throws {
        let fm = FileManager.default
        let url = chapterURL(book: book, chapter: chapter)
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        snapshotIfNeeded(url, book: book, chapter: chapter, now: now)
        try Data(text.utf8).write(to: url, options: .atomic)
    }

    /// 每章每天第一次保存前，把磁盘上已有的旧稿留一份。
    private func snapshotIfNeeded(_ url: URL, book: UUID, chapter: UUID, now: Date) {
        let fm = FileManager.default
        guard let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 0 else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let dir = historyDir(book: book, chapter: chapter)
        let target = dir.appendingPathComponent("\(formatter.string(from: now)).txt")
        guard !fm.fileExists(atPath: target.path) else { return }
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try? fm.copyItem(at: url, to: target)
    }

    // MARK: 删除

    func removeChapter(book: UUID, chapter: UUID) throws {
        let url = chapterURL(book: book, chapter: chapter)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try remove(url)
    }

    func removeBook(_ id: UUID) throws {
        let url = bookDir(id)
        guard FileManager.default.fileExists(atPath: url.path) else { return }
        try remove(url)
    }

    private func remove(_ url: URL) throws {
        if movesDeletedToTrash {
            try FileManager.default.trashItem(at: url, resultingItemURL: nil)
        } else {
            try FileManager.default.removeItem(at: url)
        }
    }

    // MARK: 导出

    /// 全书合并成一份纯文本：书名、各章标题和正文。
    func exportText(for book: Book) throws -> String {
        var parts: [String] = [book.title, ""]
        for chapter in book.chapters {
            let body = try readChapter(book: book.id, chapter: chapter.id)
            parts.append(chapter.title)
            parts.append("")
            parts.append(body.trimmingCharacters(in: .newlines))
            parts.append("")
            parts.append("")
        }
        return parts.joined(separator: "\n").trimmingCharacters(in: .newlines) + "\n"
    }

    // MARK: JSON

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
