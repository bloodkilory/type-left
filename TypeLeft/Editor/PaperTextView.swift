import AppKit

/// 正文编辑器。输入法、撤销、选择、粘贴全部交给 NSTextView，
/// 这里只在按键和鼠标事件上挂几个钩子。
final class PaperTextView: NSTextView {
    var onKeySound: ((TypeSounds.Kind) -> Void)?
    var onMouseSettled: (() -> Void)?
    private(set) var isTrackingMouse = false

    override class var isCompatibleWithResponsiveScrolling: Bool { false }

    override func keyDown(with event: NSEvent) {
        if let kind = Self.soundKind(for: event, composing: hasMarkedText()) {
            onKeySound?(kind)
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        // super 里是一个拖选循环，松开鼠标才返回
        isTrackingMouse = true
        super.mouseDown(with: event)
        isTrackingMouse = false
        onMouseSettled?()
    }

    private static func soundKind(for event: NSEvent, composing: Bool) -> TypeSounds.Kind? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if flags.contains(.command) || flags.contains(.control) { return nil }
        switch event.keyCode {
        case 36, 76:
            // 输入法组字时回车只是上屏，不换行
            return composing ? .key : .carriageReturn
        case 49:
            return composing ? .key : .space
        case 51, 117:
            return .backspace
        case 48, 53, 115, 116, 119, 121, 123...126:
            return nil
        default:
            guard let scalar = event.characters?.unicodeScalars.first else { return nil }
            // 功能键落在私用区
            return (0xF700...0xF8FF).contains(scalar.value) ? nil : .key
        }
    }
}

/// 纸上的标题和占位提示：只显示，不拦鼠标。
final class PassthroughLabel: NSTextField {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

final class StageScrollView: NSScrollView {
    var onUserScroll: (() -> Void)?

    override class var isCompatibleWithResponsiveScrolling: Bool { false }

    override func scrollWheel(with event: NSEvent) {
        onUserScroll?()
        super.scrollWheel(with: event)
    }
}
