import AppKit
import Observation
import SwiftUI
import UniformTypeIdentifiers

@Observable
final class AppModel {
    // MARK: 书架

    private(set) var books: [Book] = []
    private(set) var currentBookID: UUID?
    private(set) var currentChapterID: UUID?
    private(set) var chapterTitle = ""

    // MARK: 当前章节

    /// 每换一章加一，编辑器据此重新载入 `loadedText`。
    private(set) var loadToken = 0
    private(set) var count = 0
    private(set) var isDirty = false
    /// 最近一次写盘失败，改动还只在内存里。
    private(set) var saveFailed = false
    var errorMessage: String?

    // MARK: 设置

    var lamp: LampSettings { didSet { if lamp != oldValue { persist(lamp, key: Keys.lamp) } } }
    var typography: Typography { didSet { if typography != oldValue { persist(typography, key: Keys.typography) } } }
    /// 灯头材质、挂饰、纸色。
    var appearance: Appearance { didSet { if appearance != oldValue { persist(appearance, key: Keys.appearance) } } }
    var soundOn: Bool {
        didSet {
            sounds.isEnabled = soundOn
            if soundOn { sounds.warmUp() }
            if persistsSettings { defaults.set(soundOn, forKey: Keys.sound) }
        }
    }
    /// 底部的灯光控件在打字时自动隐藏，动一下鼠标再出现。
    var autoHideControls: Bool {
        didSet {
            if persistsSettings { defaults.set(autoHideControls, forKey: Keys.autoHide) }
            if autoHideControls { pointerMoved() } else { controlsVisible = true }
        }
    }

    // MARK: 界面

    var isLibraryOpen = false
    /// 底部控件上方的外观面板。
    var isAppearanceOpen = false {
        didSet { if isAppearanceOpen { pointerMoved() } }
    }
    private(set) var controlsVisible = true
    /// 鼠标停在控件上时不隐藏。
    @ObservationIgnored var isPointerOverControls = false
    @ObservationIgnored private var lastPointerMove = ContinuousClock.now
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var countGeneration = 0

    @ObservationIgnored private(set) var loadedText = ""
    @ObservationIgnored let sounds = TypeSounds()
    @ObservationIgnored let store: LibraryStore
    @ObservationIgnored private var index = LibraryIndex()
    @ObservationIgnored private var pendingText: String?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var dirtySince: ContinuousClock.Instant?
    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private let persistsSettings: Bool

    private enum Keys {
        static let lamp = "lamp"
        static let typography = "typography"
        static let appearance = "appearance"
        static let sound = "soundOn"
        static let autoHide = "autoHideControls"
        static let libraryPath = "TLLibraryPath"
        static let demo = "TLDemo"
    }

    /// - Parameter root: 书稿目录。不传时用启动参数 `-TLLibraryPath <目录>`，再没有就用默认位置。
    ///   指定了目录的运行（测试、演示）不读写偏好设置。
    init(root: URL? = nil) {
        let defaults = UserDefaults.standard
        var resolved = root
        if resolved == nil, let path = defaults.string(forKey: Keys.libraryPath), !path.isEmpty {
            resolved = URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        if resolved == nil, ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            // 单元测试会把应用本体拉起来，别碰真实书稿
            resolved = FileManager.default.temporaryDirectory
                .appendingPathComponent("TypeLeft-test-host-\(UUID().uuidString)", isDirectory: true)
        }
        let isolated = resolved != nil
        persistsSettings = !isolated
        store = LibraryStore(root: resolved ?? LibraryStore.defaultRoot, movesDeletedToTrash: !isolated)

        lamp = isolated ? LampSettings() : Self.load(LampSettings.self, key: Keys.lamp) ?? LampSettings()
        typography = isolated ? Typography() : Self.load(Typography.self, key: Keys.typography) ?? Typography()
        appearance = isolated ? Appearance() : Self.load(Appearance.self, key: Keys.appearance) ?? Appearance()
        // 指定目录的运行默认静音，`-TLSound YES` 可以打开
        soundOn = isolated ? defaults.bool(forKey: "TLSound") : (defaults.object(forKey: Keys.sound) as? Bool ?? true)
        autoHideControls = isolated ? true : (defaults.object(forKey: Keys.autoHide) as? Bool ?? true)
        sounds.isEnabled = soundOn

        bootstrap(seedDemo: defaults.bool(forKey: Keys.demo))
        observeAppLifecycle()
        pointerMoved()
        if soundOn {
            // 音频引擎第一次启动要几百毫秒，提前做掉，免得第一下按键卡顿
            Task { [sounds] in
                try? await Task.sleep(for: .milliseconds(600))
                sounds.warmUp()
            }
        }
    }

    // MARK: 启动

    private func bootstrap(seedDemo: Bool) {
        books = store.loadBooks()
        index = store.loadIndex()
        if books.isEmpty {
            let book = makeBook(title: Self.untitledBookTitle)
            books = [book]
            index.bookOrder = [book.id]
            do {
                try store.save(book)
                if seedDemo, let first = book.chapters.first {
                    try store.writeChapter(DemoText.chapter, book: book.id, chapter: first.id)
                }
                try store.saveIndex(index)
            } catch {
                report(error, doing: "建立书稿目录")
            }
        }
        let book = books.first { $0.id == index.lastBookID } ?? books[0]
        openBook(book)
    }

    private func observeAppLifecycle() {
        let center = NotificationCenter.default
        for name in [NSApplication.willResignActiveNotification, NSApplication.willTerminateNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { _ = self?.flushSave() }
            }
        }
    }

    // MARK: 当前书、章

    var currentBook: Book? { books.first { $0.id == currentBookID } }

    private func bookIndex(_ id: UUID?) -> Int? { books.firstIndex { $0.id == id } }

    func selectBook(_ id: UUID) {
        guard id != currentBookID, let book = books.first(where: { $0.id == id }), flushSave() else { return }
        openBook(book)
    }

    func selectChapter(_ id: UUID) {
        guard id != currentChapterID, let book = currentBook,
              let chapter = book.chapters.first(where: { $0.id == id }), flushSave() else { return }
        open(chapter, in: book)
    }

    /// 上一章（-1）或下一章（+1）。
    func stepChapter(_ delta: Int) {
        guard let book = currentBook, let i = book.chapters.firstIndex(where: { $0.id == currentChapterID }) else { return }
        let j = i + delta
        guard book.chapters.indices.contains(j) else { return }
        selectChapter(book.chapters[j].id)
    }

    private func openBook(_ book: Book) {
        var book = book
        if book.chapters.isEmpty {
            book.chapters = [makeChapter(number: 1)]
            if let i = bookIndex(book.id) { books[i] = book }
            saveBook(book)
        }
        let chapter = book.chapters.first { $0.id == book.lastChapterID } ?? book.chapters[0]
        open(chapter, in: book)
    }

    private func open(_ chapter: ChapterMeta, in book: Book) {
        let text: String
        do {
            text = try store.readChapter(book: book.id, chapter: chapter.id)
        } catch {
            report(error, doing: "读取「\(chapter.title)」")
            return
        }
        loadedText = text
        pendingText = nil
        isDirty = false
        currentBookID = book.id
        currentChapterID = chapter.id
        chapterTitle = chapter.title
        countGeneration += 1
        count = WordCounter.count(text)
        loadToken += 1

        if let i = bookIndex(book.id), let j = books[i].chapters.firstIndex(where: { $0.id == chapter.id }),
           books[i].lastChapterID != chapter.id || books[i].chapters[j].count != count {
            // 目录里的字数以实际正文为准（文件可能在别处改过）
            books[i].lastChapterID = chapter.id
            books[i].chapters[j].count = count
            saveBook(books[i])
        }
        if index.lastBookID != book.id {
            index.lastBookID = book.id
            saveIndex()
        }
    }

    // MARK: 编辑与保存

    /// 编辑器每次改动后调用。停手约一秒后落盘。
    func noteEdited(_ text: String) {
        pendingText = text
        isDirty = true
        recount(text)
        let now = ContinuousClock.now
        if let since = dirtySince, now - since > .seconds(8) {
            // 一直不停手也不能一直不存
            flushSave()
            return
        }
        if dirtySince == nil { dirtySince = now }
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            _ = self?.flushSave()
        }
    }

    /// 短文当场数；长章节数一遍要好几毫秒，放到后台去数，不拖慢按键。
    private func recount(_ text: String) {
        countGeneration += 1
        guard text.utf16.count > 12_000 else {
            count = WordCounter.count(text)
            return
        }
        let generation = countGeneration
        Task.detached(priority: .userInitiated) { [weak self] in
            let value = WordCounter.count(text)
            await MainActor.run {
                guard let self, self.countGeneration == generation else { return }
                self.count = value
            }
        }
    }

    // MARK: 底部控件的显隐

    /// 鼠标在窗口里动了：显示控件，停住几秒后再隐藏。
    func pointerMoved() {
        lastPointerMove = ContinuousClock.now
        if !controlsVisible { controlsVisible = true }
        guard autoHideControls, hideTask == nil else { return }
        hideTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                let remaining = self.lastPointerMove + .milliseconds(2600) - ContinuousClock.now
                if remaining > .zero {
                    try? await Task.sleep(for: remaining)
                } else if self.isPointerOverControls || self.isAppearanceOpen {
                    try? await Task.sleep(for: .milliseconds(600))
                } else {
                    self.hideTask = nil
                    if self.autoHideControls { self.controlsVisible = false }
                    return
                }
            }
        }
    }

    /// 开始打字：马上让开。
    func typingBegan() {
        if isAppearanceOpen { isAppearanceOpen = false }
        guard autoHideControls, controlsVisible else { return }
        hideTask?.cancel()
        hideTask = nil
        controlsVisible = false
    }

    /// 立刻把没保存的改动写盘。写失败时返回 false，改动留在内存里等下次重试。
    @discardableResult
    func flushSave() -> Bool {
        saveTask?.cancel()
        saveTask = nil
        dirtySince = nil
        guard let text = pendingText else {
            isDirty = false
            return true
        }
        guard let bookID = currentBookID, let chapterID = currentChapterID else { return true }
        do {
            try store.writeChapter(text, book: bookID, chapter: chapterID)
        } catch {
            saveFailed = true
            report(error, doing: "保存「\(chapterTitle)」")
            return false
        }
        saveFailed = false
        pendingText = nil
        loadedText = text
        isDirty = false
        if let i = bookIndex(bookID), let j = books[i].chapters.firstIndex(where: { $0.id == chapterID }) {
            books[i].chapters[j].count = WordCounter.count(text)
            books[i].chapters[j].updatedAt = Date()
            saveBook(books[i])
        }
        return true
    }

    private func saveBook(_ book: Book) {
        do { try store.save(book) } catch { report(error, doing: "保存「\(book.title)」的目录") }
    }

    private func saveIndex() {
        do { try store.saveIndex(index) } catch { report(error, doing: "保存书架") }
    }

    /// - Parameter what: 正在做的事，例如“保存「第一章」”。英文里接在 “Couldn't” 后面。
    private func report(_ error: Error, doing what: String.LocalizationValue) {
        let action = String(localized: what)
        errorMessage = String(localized: "\(action)时出错：\(error.localizedDescription)")
    }

    var isShowingError: Bool {
        get { errorMessage != nil }
        set { if !newValue { errorMessage = nil } }
    }

    // MARK: 新建、改名、排序、删除

    func addChapter() {
        guard flushSave(), let i = bookIndex(currentBookID) else { return }
        let chapter = makeChapter(number: books[i].chapters.count + 1)
        books[i].chapters.append(chapter)
        saveBook(books[i])
        open(chapter, in: books[i])
    }

    func addBook() {
        guard flushSave() else { return }
        let book = makeBook(title: Self.untitledBookTitle)
        books.append(book)
        index.bookOrder = books.map(\.id)
        saveBook(book)
        saveIndex()
        openBook(book)
    }

    func renameChapter(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let i = bookIndex(currentBookID),
              let j = books[i].chapters.firstIndex(where: { $0.id == id }) else { return }
        books[i].chapters[j].title = title
        saveBook(books[i])
        if id == currentChapterID { chapterTitle = title }
    }

    func renameBook(_ id: UUID, to title: String) {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let i = bookIndex(id) else { return }
        books[i].title = title
        saveBook(books[i])
    }

    func moveChapters(from source: IndexSet, to destination: Int) {
        guard let i = bookIndex(currentBookID) else { return }
        books[i].chapters.move(fromOffsets: source, toOffset: destination)
        saveBook(books[i])
    }

    func deleteChapter(_ id: UUID) {
        guard let i = bookIndex(currentBookID),
              let j = books[i].chapters.firstIndex(where: { $0.id == id }) else { return }
        if id == currentChapterID { guard flushSave() else { return } }
        do {
            try store.removeChapter(book: books[i].id, chapter: id)
        } catch {
            report(error, doing: "删除「\(books[i].chapters[j].title)」")
            return
        }
        books[i].chapters.remove(at: j)
        if books[i].chapters.isEmpty {
            books[i].chapters = [makeChapter(number: 1)]
        }
        saveBook(books[i])
        if id == currentChapterID {
            let next = books[i].chapters[min(j, books[i].chapters.count - 1)]
            open(next, in: books[i])
        }
    }

    func deleteBook(_ id: UUID) {
        guard let i = bookIndex(id) else { return }
        if id == currentBookID { guard flushSave() else { return } }
        do {
            try store.removeBook(id)
        } catch {
            report(error, doing: "删除「\(books[i].title)」")
            return
        }
        books.remove(at: i)
        if books.isEmpty {
            let book = makeBook(title: Self.untitledBookTitle)
            books = [book]
            saveBook(book)
        }
        index.bookOrder = books.map(\.id)
        saveIndex()
        if id == currentBookID {
            openBook(books[min(i, books.count - 1)])
        }
    }

    private func makeBook(title: String) -> Book {
        Book(id: UUID(), title: title, chapters: [makeChapter(number: 1)], createdAt: Date())
    }

    private func makeChapter(number: Int) -> ChapterMeta {
        ChapterMeta(id: UUID(), title: Self.chapterTitle(number), count: 0, updatedAt: Date())
    }

    /// 新书的默认书名。
    static var untitledBookTitle: String { String(localized: "未命名小说") }

    /// 新章节的默认标题：中文界面是“第一章”，英文界面是“Chapter 1”。
    static func chapterTitle(_ number: Int) -> String {
        guard Bundle.main.preferredLocalizations.first?.hasPrefix("zh") ?? true else {
            return String(localized: "第\(number)章")
        }
        let formatter = NumberFormatter()
        formatter.locale = Locale(identifier: "zh_Hans_CN")
        formatter.numberStyle = .spellOut
        return "第\(formatter.string(from: number as NSNumber) ?? "\(number)")章"
    }

    // MARK: 设置的读写

    var lampLevel: Int {
        get { lamp.level }
        set { lamp.level = newValue }
    }

    var lampSpreadIndex: Int {
        get { lamp.spreadIndex }
        set { lamp.spreadIndex = newValue }
    }

    var lampRangeIndex: Int {
        get { lamp.rangeIndex }
        set { lamp.rangeIndex = newValue }
    }

    /// 黑夜模式（暗纸加灯光）。关掉是白天。
    var isNight: Bool {
        get { lamp.isOn }
        set { lamp.isOn = newValue }
    }

    var headMaterial: HeadMaterial {
        get { appearance.material }
        set { appearance.material = newValue }
    }

    var charm: Charm {
        get { appearance.charm }
        set { appearance.charm = newValue }
    }

    var paperTone: PaperTone {
        get { appearance.paper }
        set { appearance.paper = newValue }
    }

    var fontChoice: FontChoice {
        get { typography.font }
        set { typography.font = newValue }
    }

    var indentFirstLine: Bool {
        get { typography.indentFirstLine }
        set { typography.indentFirstLine = newValue }
    }

    func changeFontSize(by delta: Double) {
        let range = Typography.sizeRange
        typography.size = min(max(typography.size + delta, range.lowerBound), range.upperBound)
    }

    func resetFontSize() {
        typography.size = Typography.defaultSize
    }

    private func persist<T: Encodable>(_ value: T, key: String) {
        guard persistsSettings, let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }

    private static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    // MARK: 打开外面的 txt

    /// 让用户挑 txt 文件来打开。
    func openTextFiles() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.plainText, .text]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.message = String(localized: "选择要打开的文本文件。会导入成一本新书并自动整理排版，原文件不会改动。")
        guard panel.runModal() == .OK else { return }
        importTextFiles(panel.urls)
    }

    /// 把 txt 导入成新书：识别编码、整理排版、按章节标题拆章。原文件不动。
    func importTextFiles(_ urls: [URL]) {
        guard !urls.isEmpty, flushSave() else { return }
        var imported: Book?
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else {
                errorMessage = String(localized: "打不开「\(url.lastPathComponent)」。")
                continue
            }
            guard let parsed = TextImporter.importFile(data) else {
                errorMessage = String(localized: "认不出「\(url.lastPathComponent)」的文字编码，没有导入。")
                continue
            }
            // 正文开头有书名就用它，没有才用文件名
            var book = Book(
                id: UUID(), title: parsed.title ?? url.deletingPathExtension().lastPathComponent,
                chapters: [], createdAt: Date()
            )
            do {
                for chapter in parsed.chapters {
                    let meta = ChapterMeta(
                        id: UUID(), title: chapter.title, count: WordCounter.count(chapter.body), updatedAt: Date()
                    )
                    try store.writeChapter(chapter.body, book: book.id, chapter: meta.id)
                    book.chapters.append(meta)
                }
                try store.save(book)
            } catch {
                report(error, doing: "导入「\(url.lastPathComponent)」")
                continue
            }
            books.append(book)
            imported = book
        }
        guard let imported else { return }
        index.bookOrder = books.map(\.id)
        saveIndex()
        openBook(imported)
        // 打开目录，让人看到拆出来的章节
        isLibraryOpen = true
    }

    // MARK: 导出、Finder

    func exportCurrentChapter() {
        guard flushSave(), let book = currentBook, let chapterID = currentChapterID else { return }
        do {
            let body = try store.readChapter(book: book.id, chapter: chapterID)
            save("\(chapterTitle)\n\n\(body)", suggestedName: "\(book.title) \(chapterTitle)")
        } catch {
            report(error, doing: "导出「\(chapterTitle)」")
        }
    }

    func exportCurrentBook() {
        guard flushSave(), let book = currentBook else { return }
        do {
            save(try store.exportText(for: book), suggestedName: book.title)
        } catch {
            report(error, doing: "导出「\(book.title)」")
        }
    }

    private func save(_ text: String, suggestedName: String) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = suggestedName.replacingOccurrences(of: "/", with: "-") + ".txt"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(text.utf8).write(to: url, options: .atomic)
        } catch {
            report(error, doing: "导出")
        }
    }

    func revealInFinder() {
        flushSave()
        if let bookID = currentBookID, let chapterID = currentChapterID {
            let url = store.chapterURL(book: bookID, chapter: chapterID)
            if FileManager.default.fileExists(atPath: url.path) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
                return
            }
        }
        NSWorkspace.shared.open(store.root)
    }
}

/// 演示和截图用的示例正文（启动参数 `-TLDemo YES`，只在书架为空时写入）。
nonisolated enum DemoText {
    static let chapter = """
    雨是后半夜落下来的。阿榆醒的时候，檐下那盏灯还亮着，光晕里有细细的水线，一根一根往下坠。

    她披衣坐到桌前，把昨天没写完的那页纸重新卷进打字机。The carriage slid back with a soft click, as if the machine had been waiting for her all night.

    “写到哪儿了？”她问自己。

    写到渡口。写到那个人撑着一把旧伞站在船头，回头看了一眼，什么也没说。

    她敲下第一个字，声音在空屋子里格外清楚。
    """
}
