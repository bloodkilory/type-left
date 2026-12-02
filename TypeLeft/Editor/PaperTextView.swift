import AppKit

/// 正文编辑器。输入法、撤销、选择、粘贴全部交给 NSTextView，
/// 这里只在按键和鼠标事件上挂几个钩子。
final class PaperTextView: NSTextView {
    var onKeySound: ((TypeSounds.Kind) -> Void)?
    var onMouseSettled: (() -> Void)?
    /// 有文本文件被拖进来。
    var onDropFiles: (([URL]) -> Void)?
    private(set) var isTrackingMouse = false

    // MARK: 拖入文件

    private func droppedTextFiles(_ sender: NSDraggingInfo) -> [URL] {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true,
            .urlReadingContentsConformToTypes: ["public.plain-text", "public.text"],
        ]
        return sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL] ?? []
    }

    override var acceptableDragTypes: [NSPasteboard.PasteboardType] {
        super.acceptableDragTypes + [.fileURL]
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedTextFiles(sender).isEmpty ? super.draggingEntered(sender) : .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        droppedTextFiles(sender).isEmpty ? super.draggingUpdated(sender) : .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let files = droppedTextFiles(sender)
        guard !files.isEmpty else { return super.performDragOperation(sender) }
        onDropFiles?(files)
        return true
    }

    override class var isCompatibleWithResponsiveScrolling: Bool { false }

    // MARK: 不显示光标

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {}

    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        // 新系统里光标是一个单独的小视图
        if let indicator = subview as? NSTextInsertionIndicator {
            indicator.displayMode = .hidden
        }
    }

    override func keyDown(with event: NSEvent) {
        let keyStart = CACurrentMediaTime()
        defer {
            if DebugLog.frames {
                FileHandle.standardError.write(String(format: "key %.2f ms\n", (CACurrentMediaTime() - keyStart) * 1000).data(using: .utf8)!)
            }
        }
        if let kind = Self.soundKind(for: event, composing: hasMarkedText()) {
            onKeySound?(kind)
        }
        super.keyDown(with: event)
    }

    /// 纸的上半截是弯过去显示的：鼠标点在那里时，把位置换算回没弯之前的地方（窗口坐标）。
    var remapLocation: ((NSPoint) -> NSPoint)?

    override func mouseDown(with event: NSEvent) {
        var event = event
        if let target = remapLocation?(event.locationInWindow), target != event.locationInWindow,
           let moved = NSEvent.mouseEvent(
            with: event.type, location: target, modifierFlags: event.modifierFlags,
            timestamp: event.timestamp, windowNumber: event.windowNumber, context: nil,
            eventNumber: event.eventNumber, clickCount: event.clickCount, pressure: event.pressure
           ) {
            event = moved
        }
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
