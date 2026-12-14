import SwiftUI
import AppKit

// 代码输入框：NSScrollView + NSTextView，输入规则见 JSONTyping.swift
struct CodeEditor: NSViewRepresentable {
    @Binding var text: String
    var json: Bool
    var mark: Int? = nil                       // 要标小点的位置
    var onMark: (CGFloat?) -> Void = { _ in }   // 那一行现在在多高

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let sv = NSScrollView(), tv = EditorTextView(frame: .zero)
        tv.minSize = NSSize(width: 0, height: 0)
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [.width]
        tv.textContainer?.widthTracksTextView = true   // 自动换行
        tv.textContainer?.lineFragmentPadding = 0
        tv.textContainerInset = NSSize(width: 20, height: 6)
        tv.font = NSFont(name: "JetBrains Mono", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
        tv.textColor = NSColor(C.fg)
        tv.insertionPointColor = .controlAccentColor
        tv.drawsBackground = false
        tv.allowsUndo = true
        tv.isRichText = false
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.delegate = context.coordinator; context.coordinator.view = tv
        tv.json = json
        tv.string = text
        sv.documentView = tv
        sv.drawsBackground = false
        sv.borderType = .noBorder
        sv.hasVerticalScroller = false   // 竖滚动条隐藏，滚轮和触控板照常
        sv.hasHorizontalScroller = false
        sv.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: sv.contentView, queue: .main) { [weak c = context.coordinator] _ in MainActor.assumeIsolated { c?.locate() } }
        return sv
    }

    func updateNSView(_ sv: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let tv = sv.documentView as? EditorTextView else { return }
        tv.json = json
        defer { context.coordinator.locate() }
        // 拼音组字中、或文字相同时不覆盖，避免光标乱跳
        if tv.string != text && !tv.hasMarkedText() {
            let sel = tv.selectedRange()
            tv.string = text
            context.coordinator.undo.removeAllActions()
            tv.setSelectedRange(NSRange(location: min(sel.location, tv.string.utf16.count), length: 0))
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: CodeEditor
        init(_ parent: CodeEditor) { self.parent = parent }
        /// 每个输入框自己的撤销记录。撤销、恢复时系统不发“内容变了”，要自己存回去
        lazy var undo: UndoManager = {
            let u = UndoManager()
            for n in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
                NotificationCenter.default.addObserver(forName: n, object: u, queue: nil) { [weak self] _ in MainActor.assumeIsolated { if let self, let t = self.view { self.parent.text = t.string } } }
            }
            return u
        }()
        weak var view: NSTextView?
        private var lastY: CGFloat?
        func locate() {
            var y: CGFloat?
            if let t = view, let at = parent.mark, let l = t.layoutManager, !t.string.isEmpty {
                let r = l.lineFragmentUsedRect(forGlyphAt: l.glyphIndexForCharacter(at: min(at, t.string.utf16.count - 1)), effectiveRange: nil)
                let v = r.midY + t.textContainerOrigin.y - (t.enclosingScrollView?.contentView.bounds.minY ?? 0)
                if v > 0, v < t.enclosingScrollView?.contentView.bounds.height ?? 0 { y = v }
            }
            if y != lastY { lastY = y; let f = parent.onMark; DispatchQueue.main.async { f(y) } }
        }
        func undoManager(for view: NSTextView) -> UndoManager? { undo }
        func textDidChange(_ n: Notification) {
            guard let tv = n.object as? NSTextView else { return }
            parent.text = tv.string
        }
    }
}

// 覆盖输入动作，按 JSONTyping 的规则改写；组字和多字符输入一律走原样 super
final class EditorTextView: NSTextView {
    var json = true

    override func insertText(_ input: Any, replacementRange: NSRange) {
        guard !hasMarkedText(), replacementRange.location == NSNotFound,
              json, let raw = (input as? String) ?? (input as? NSAttributedString)?.string else {
            return super.insertText(input, replacementRange: replacementRange)
        }
        let s = JSONTyping.fix(raw, in: string, at: selectedRange().location)
        if let e = JSONTyping.type(s, in: string, at: selectedRange()) { apply(e) } else { super.insertText(s, replacementRange: replacementRange) }
    }

    override func insertNewline(_ sender: Any?) {
        guard !hasMarkedText(), let e = JSONTyping.newline(in: string, at: selectedRange(), json: json) else {
            return super.insertNewline(sender)
        }
        apply(e)
    }

    override func deleteBackward(_ sender: Any?) {
        guard json, !hasMarkedText(), let e = JSONTyping.backspace(in: string, at: selectedRange()) else {
            return super.deleteBackward(sender)
        }
        apply(e)
    }

    override func insertTab(_ sender: Any?) {
        guard !hasMarkedText(), let e = JSONTyping.tab(in: string, at: selectedRange(), back: false) else {
            return super.insertTab(sender)
        }
        apply(e)
    }

    override func insertBacktab(_ sender: Any?) {
        guard !hasMarkedText(), let e = JSONTyping.tab(in: string, at: selectedRange(), back: true) else {
            return super.insertBacktab(sender)
        }
        apply(e)
    }

    // 统一走 shouldChangeText / replaceCharacters / didChangeText，撤销和绑定都能跟上
    private func apply(_ e: JSONTyping.Edit) {
        if e.range.length > 0 || !e.insert.isEmpty {
            guard shouldChangeText(in: e.range, replacementString: e.insert) else { return }
            replaceCharacters(in: e.range, with: e.insert)
            didChangeText()
        }
        setSelectedRange(NSRange(location: e.caret, length: 0))
        scrollRangeToVisible(NSRange(location: e.caret, length: 0))
    }
}
