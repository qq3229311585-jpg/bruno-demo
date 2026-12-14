import SwiftUI

/// 地址栏的输入框：边打边上色。用系统的单行输入框，拼音、撤销、横向滚动都是原生的，这里只在每次改动后重新涂颜色
struct URLField: NSViewRepresentable {
    let text: String
    let hint: String
    let paint: (String) -> [(NSRange, Color)]
    let change: (String) -> Void
    let tab: () -> Bool            // 空着时按 Tab，返回 true 表示已经处理
    let submit: () -> Void, stop: () -> Void

    private static let font = NSFont(name: "JetBrainsMono-Regular", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
    private static var base: [NSAttributedString.Key: Any] { [.font: font, .foregroundColor: NSColor(C.fg)] }

    final class Field: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            Task { [weak self] in   // 刚放进窗口时不一定要得到光标，没拿到就再要
                for _ in 0..<20 {
                    guard let self, let w = self.window else { return }
                    if self.currentEditor() == nil { w.makeFirstResponder(self) }
                    if let e = self.currentEditor() { e.selectedRange = NSRange(location: e.string.utf16.count, length: 0); return }
                    try? await Task.sleep(for: .milliseconds(20))
                }
            }
        }
    }
    final class Boss: NSObject, NSTextFieldDelegate {
        var o: URLField
        weak var field: NSTextField?
        init(_ o: URLField) {
            self.o = o; super.init()
            for n in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] { NotificationCenter.default.addObserver(self, selector: #selector(undone), name: n, object: nil) }
        }
        /// 撤销和重做不会走“文字变了”那条通知，自己同步一下
        @objc private func undone() {
            DispatchQueue.main.async { [weak self] in
                guard let self, let f = self.field, let e = f.currentEditor() as? NSTextView, !e.hasMarkedText(), e.string != self.o.text else { return }
                self.o.change(e.string); self.color(f)
            }
        }
        @MainActor func color(_ f: NSTextField) {
            guard let e = f.currentEditor() as? NSTextView, let s = e.textStorage, !e.hasMarkedText() else { return }   // 拼音还没选定时不动它
            s.beginEditing()
            s.setAttributes(URLField.base, range: NSRange(location: 0, length: s.length))
            for (r, c) in o.paint(e.string) where NSMaxRange(r) <= s.length { s.addAttribute(.foregroundColor, value: NSColor(c), range: r) }
            s.endEditing()
            e.typingAttributes = URLField.base
        }
        func controlTextDidBeginEditing(_ n: Notification) { prepare(n) }
        private func prepare(_ n: Notification) {
            guard let e = n.userInfo?["NSFieldEditor"] as? NSTextView else { return }
            e.isAutomaticQuoteSubstitutionEnabled = false; e.isAutomaticDashSubstitutionEnabled = false; e.isAutomaticTextReplacementEnabled = false; e.isContinuousSpellCheckingEnabled = false
        }
        func controlTextDidChange(_ n: Notification) {
            guard let f = n.object as? NSTextField, let e = f.currentEditor() as? NSTextView, !e.hasMarkedText() else { return }
            prepare(n); o.change(e.string); color(f)
        }
        func controlTextDidEndEditing(_ n: Notification) { let o = o; DispatchQueue.main.async { o.stop() } }
        func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
            switch s {
            case #selector(NSResponder.insertNewline(_:)): o.submit(); return true
            case #selector(NSResponder.cancelOperation(_:)): o.stop(); return true
            case #selector(NSResponder.insertTab(_:)): return textView.string.isEmpty && o.tab()
            default: return false
            }
        }
    }
    func makeCoordinator() -> Boss { Boss(self) }
    func makeNSView(context: Context) -> Field {
        let f = Field(); f.isBordered = false; f.drawsBackground = false; f.focusRingType = .none; f.font = Self.font; f.allowsEditingTextAttributes = true
        f.cell?.usesSingleLineMode = true; f.cell?.isScrollable = true; f.cell?.wraps = false; f.lineBreakMode = .byClipping
        f.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.font: Self.font, .foregroundColor: NSColor(C.sub)])
        f.setContentHuggingPriority(.defaultLow, for: .horizontal); f.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        f.setAccessibilityLabel("编辑地址"); f.delegate = context.coordinator; context.coordinator.field = f
        let s = NSMutableAttributedString(string: text, attributes: Self.base)
        for (r, c) in paint(text) { s.addAttribute(.foregroundColor, value: NSColor(c), range: r) }
        f.attributedStringValue = s
        return f
    }
    func updateNSView(_ f: Field, context: Context) {
        context.coordinator.o = self
        guard let e = f.currentEditor() as? NSTextView, !e.hasMarkedText() else { return }
        if e.string != text { e.insertText(text, replacementRange: NSRange(location: 0, length: e.string.utf16.count)) }   // 走正常输入，能撤销
        context.coordinator.color(f)
    }
}
