import SwiftUI

struct RootView: View {
    @Bindable var model: AppModel

    var body: some View {
        ZStack {
            StageHost(model: model)
                .ignoresSafeArea()
            if model.isAppearanceOpen {
                // 外观面板开着时，点纸面收起；这一层在底部控件下面，白天 / 黑夜照样能点
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { model.isAppearanceOpen = false }
            }
            VStack(spacing: 0) {
                TopBar(model: model)
                Spacer(minLength: 0)
                ControlBar(model: model)
            }
            AppearanceOverlay(model: model)
            LibraryOverlay(model: model)
        }
        .frame(minWidth: 880, minHeight: 620)
        .background { Theme.desk.color.ignoresSafeArea() }
        .preferredColorScheme(.dark)
        .task { await ArtThumbnails.warmUp() }
        .alert("出了点问题", isPresented: $model.isShowingError) {
            Button("好") {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        #if DEBUG
        .onAppear { DebugScenario.apply(to: model) }
        #endif
    }
}

/// 目录面板从左侧滑出，其余部分压暗；点暗处或按 Esc 收起。
private struct LibraryOverlay: View {
    let model: AppModel

    var body: some View {
        ZStack(alignment: .leading) {
            if model.isLibraryOpen {
                Color.black.opacity(0.42)
                    .ignoresSafeArea()
                    .contentShape(Rectangle())
                    .onTapGesture { model.isLibraryOpen = false }
                    .transition(.opacity)
                LibraryPanel(model: model)
                    .frame(width: 300)
                    .frame(maxHeight: .infinity)
                    .ignoresSafeArea()
                    .transition(.move(edge: .leading))
            }
        }
        .animation(.easeOut(duration: 0.22), value: model.isLibraryOpen)
    }
}

/// 外观面板从右侧滑出。画面不压暗，方便边选边看；点纸面或按 Esc 收起。
private struct AppearanceOverlay: View {
    let model: AppModel

    #if DEBUG
    /// `-TLSlowPanel YES`：面板放慢到 3 秒滑出，用来逐帧看。
    static let panelDuration = UserDefaults.standard.bool(forKey: "TLSlowPanel") ? 3.0 : 0.22
    #else
    static let panelDuration = 0.22
    #endif

    var body: some View {
        ZStack(alignment: .trailing) {
            if model.isAppearanceOpen {
                AppearancePanel(model: model)
                    .ignoresSafeArea()
                    .transition(.move(edge: .trailing))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
        .animation(.easeOut(duration: Self.panelDuration), value: model.isAppearanceOpen)
    }
}

#if DEBUG
/// 截图用：`-TLScenario library|day|wide|narrow|chapters|big|small|panel`，
/// 以及 `-TLLook 材质,挂饰,纸张,day|night`（例如 `porcelain,tassel,green,day`）。
enum DebugScenario {
    static func apply(to model: AppModel) {
        if let look = UserDefaults.standard.string(forKey: "TLLook") {
            let parts = look.split(separator: ",").map(String.init)
            var appearance = model.appearance
            if parts.count > 0, let value = HeadMaterial(rawValue: parts[0]) { appearance.material = value }
            if parts.count > 1, let value = Charm(rawValue: parts[1]) { appearance.charm = value }
            if parts.count > 2, let value = PaperTone(rawValue: parts[2]) { appearance.paper = value }
            model.appearance = appearance
            if parts.count > 3 { model.isNight = parts[3] != "day" }
        }
        switch UserDefaults.standard.string(forKey: "TLScenario") {
        case "library":
            model.isLibraryOpen = true
        case "day":
            model.isNight = false
        case "rename":
            // 打开着的章节过一会儿改名，看纸上的标题是否跟着变
            Task {
                try? await Task.sleep(for: .seconds(1.5))
                if let id = model.currentChapterID { model.renameChapter(id, to: "第一章 改过的名字") }
            }
        case "panel":
            model.isAppearanceOpen = true
        case "panellater":
            Task {
                try? await Task.sleep(for: .seconds(2.5))
                model.isAppearanceOpen = true
            }
        case "front":
            // 把窗口激活到前台，用来核对只有当前窗口才有的东西（光标）
            NSApp.activate(ignoringOtherApps: true)
        case "wide":
            model.lamp = LampSettings(isOn: true, level: 10, spread: 182, range: 2.4)
        case "narrow":
            model.lamp = LampSettings(isOn: true, level: 1, spread: 82, range: 0.6)
        case "big":
            model.typography = Typography(font: .american, size: 28, indentFirstLine: false)
        case "small":
            // 缩到最小窗口，看布局怎么收
            Task {
                try? await Task.sleep(for: .seconds(1))
                if let window = NSApp.windows.first(where: { $0.isVisible && $0.frame.width > 600 }) {
                    var frame = window.frame
                    frame.origin.y += frame.height - 620
                    frame.size = NSSize(width: 880, height: 620)
                    window.setFrame(frame, display: true)
                }
            }
        case "chapters":
            // 新建第二章并改名，稍后打开目录
            model.addChapter()
            if let id = model.currentChapterID { model.renameChapter(id, to: "第二章 渡口") }
            Task {
                try? await Task.sleep(for: .seconds(4))
                model.isLibraryOpen = true
            }
        default:
            break
        }
    }
}
#endif
