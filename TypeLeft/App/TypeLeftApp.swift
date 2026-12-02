import SwiftUI

@main
struct TypeLeftApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = AppModel()

    #if DEBUG
    init() {
        // `-TLArtSheet <路径>`：把所有材质和挂饰画成一张总览图就退出
        if let path = UserDefaults.standard.string(forKey: "TLArtSheet"), let sheet = HeadArt.contactSheet() {
            let data = NSBitmapImageRep(cgImage: sheet).representation(using: .png, properties: [:])
            try? data?.write(to: URL(fileURLWithPath: path))
            exit(0)
        }
    }
    #endif

    var body: some Scene {
        Window("Type Left", id: "main") {
            RootView(model: model)
                .onAppear {
                    // 从访达“打开方式”或拖到程序坞图标上的文件，由应用代理转过来
                    appDelegate.openHandler = { [model] urls in model.importTextFiles(urls) }
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 800)
        .windowResizability(.contentMinSize)
        .commands {
            AppCommands(model: model)
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 窗口还没出来时收到的文件先存着，等处理函数接上再交过去。
    private var pendingURLs: [URL] = []
    var openHandler: (([URL]) -> Void)? {
        didSet {
            guard let openHandler, !pendingURLs.isEmpty else { return }
            let urls = pendingURLs
            pendingURLs = []
            openHandler(urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func application(_ application: NSApplication, open urls: [URL]) {
        let files = urls.filter(\.isFileURL)
        if let openHandler {
            openHandler(files)
        } else {
            pendingURLs += files
        }
    }
}

struct AppCommands: Commands {
    @Bindable var model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建章节") { model.addChapter() }
                .keyboardShortcut("n")
            Button("新建一本书") { model.addBook() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button("打开文本文件…") { model.openTextFiles() }
                .keyboardShortcut("o")
            Divider()
            Button("导出本章…") { model.exportCurrentChapter() }
            Button("导出全书…") { model.exportCurrentBook() }
                .keyboardShortcut("e", modifiers: [.command, .shift])
            Divider()
            Button("在 Finder 中显示书稿") { model.revealInFinder() }
        }

        TextEditingCommands()

        CommandMenu("写作") {
            Toggle("目录", isOn: $model.isLibraryOpen)
                .keyboardShortcut("s", modifiers: [.command, .control])
            Button("上一章") { model.stepChapter(-1) }
                .keyboardShortcut(.upArrow, modifiers: [.command, .option])
            Button("下一章") { model.stepChapter(1) }
                .keyboardShortcut(.downArrow, modifiers: [.command, .option])
            Divider()
            Toggle("黑夜模式", isOn: $model.isNight)
                .keyboardShortcut("l")
            Picker("灯头材质", selection: $model.headMaterial) {
                ForEach(HeadArt.availableMaterials) { item in
                    Text(item.title).tag(item)
                }
            }
            Picker("挂饰", selection: $model.charm) {
                ForEach(Charm.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            Picker("纸张", selection: $model.paperTone) {
                ForEach(PaperTone.allCases) { item in
                    Text(item.title).tag(item)
                }
            }
            Divider()
            Toggle("打字声音", isOn: $model.soundOn)
            Toggle("打字时隐藏底部控件", isOn: $model.autoHideControls)
            Toggle("段首缩进两字", isOn: $model.indentFirstLine)
            Divider()
            Picker("字体", selection: $model.fontChoice) {
                ForEach(FontChoice.allCases) { choice in
                    Text(choice.title).tag(choice)
                }
            }
            Button("放大") { model.changeFontSize(by: 1) }
                .keyboardShortcut("+")
            Button("缩小") { model.changeFontSize(by: -1) }
                .keyboardShortcut("-")
            Button("默认字号") { model.resetFontSize() }
                .keyboardShortcut("0")
        }
    }
}
