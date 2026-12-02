import SwiftUI

/// 把 AppKit 的打字机画面接进 SwiftUI。
/// 正文由 `StageView` 里的 NSTextView 持有，这里只在换章、改设置时往下传。
struct EditorStage: NSViewRepresentable {
    let model: AppModel
    let loadToken: Int
    let chapterTitle: String
    let lamp: LampSettings
    let appearance: Appearance
    let typography: Typography
    let leds: LEDState
    let isCovered: Bool

    final class Coordinator {
        var loadToken = -1
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> StageView {
        let view = StageView()
        view.onTextChange = { [model] text in model.noteEdited(text) }
        view.onKeySound = { [model] kind in
            model.sounds.play(kind)
            model.typingBegan()
        }
        view.onPointerMove = { [model] in model.pointerMoved() }
        view.onDropFiles = { [model] urls in model.importTextFiles(urls) }
        return view
    }

    func updateNSView(_ view: StageView, context: Context) {
        view.typography = typography
        view.lamp = lamp
        view.look = appearance
        view.leds = leds
        view.chapterTitle = chapterTitle
        if context.coordinator.loadToken != loadToken {
            context.coordinator.loadToken = loadToken
            view.load(text: model.loadedText)
        }
        view.isCovered = isCovered
    }
}

struct StageHost: View {
    let model: AppModel

    var body: some View {
        EditorStage(
            model: model,
            loadToken: model.loadToken,
            chapterTitle: model.chapterTitle,
            lamp: model.lamp,
            appearance: model.appearance,
            typography: model.typography,
            leds: LEDState(saved: !model.isDirty, lampOn: model.lamp.isOn, warning: model.saveFailed),
            isCovered: model.isLibraryOpen
        )
    }
}
