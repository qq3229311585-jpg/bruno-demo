import SwiftUI

/// AI 的输入框。用系统文本框自己量高度，拼音还没选定的字也算进去，所以打到哪高度就到哪，不会被截断
struct GrowField: NSViewRepresentable {
    @Binding var text: String
    @Binding var height: CGFloat
    let hint: String
    var enabled = true
    let focus: Int                      // 加一就把光标放进来
    let key: (Key) -> Bool              // 回车、上下、Tab；返回 true 表示已经处理了
    enum Key { case enter, up, down, tab }
    static let pad: CGFloat = 14, most = 6

    /// 面板弹开时的动画会把文字层带偏，停在随便一个位置，字就忽高忽低。这里钉死：横向不动，竖向只在真的放不下时才滚
    final class Clip: NSClipView {
        private func fix(_ p: NSPoint) -> NSPoint { NSPoint(x: 0, y: min(max(p.y, 0), max(0, ((documentView as? Box)?.full ?? 0) - bounds.height))) }
        override func constrainBoundsRect(_ r: NSRect) -> NSRect { NSRect(origin: fix(r.origin), size: r.size) }
        override func setBoundsOrigin(_ p: NSPoint) { super.setBoundsOrigin(fix(p)) }
    }
    final class Box: NSTextView {
        var owner: GrowField?
        var full: CGFloat = 0   // 全部文字要多高
        override func setFrameOrigin(_ p: NSPoint) { super.setFrameOrigin(.zero) }
        private func settle() {
            if frame.origin != .zero { super.setFrameOrigin(.zero) }
            if let w = superview?.bounds.width, w > 1, abs(w - frame.width) > 0.5 { setFrameSize(NSSize(width: w, height: frame.height)) }
            if let c = superview as? Clip, c.bounds.origin.x != 0 || c.bounds.origin.y > max(0, full - c.bounds.height) || c.bounds.origin.y < 0 { c.setBoundsOrigin(c.bounds.origin) }
        }
        override func viewWillDraw() { settle(); super.viewWillDraw() }
        private var line: CGFloat { layoutManager?.defaultLineHeight(for: font!) ?? 16 }
        func measure() {
            guard let l = layoutManager, let c = textContainer else { return }
            l.ensureLayout(for: c)
            let n = max(line, l.usedRect(for: c).height); full = ceil(n) + GrowField.pad * 2; settle()
            let h = ceil(min(n, line * CGFloat(GrowField.most))) + GrowField.pad * 2
            if let o = owner, abs(o.height - h) > 0.5 { DispatchQueue.main.async { o.height = h } }
            needsDisplay = true
        }
        override func didChangeText() { super.didChangeText(); if !hasMarkedText() { owner?.text = string }; measure() }
        override func setMarkedText(_ s: Any, selectedRange: NSRange, replacementRange: NSRange) { super.setMarkedText(s, selectedRange: selectedRange, replacementRange: replacementRange); measure(); scrollRangeToVisible(self.selectedRange()) }
        override func unmarkText() { super.unmarkText(); owner?.text = string; measure() }
        override func setFrameSize(_ s: NSSize) { let w = frame.width; super.setFrameSize(s); if w != s.width { measure() } }
        override func draw(_ r: NSRect) {
            super.draw(r)
            guard string.isEmpty, let o = owner else { return }   // 提示字离光标远一点，不贴在一起
            (o.hint as NSString).draw(at: NSPoint(x: textContainerOrigin.x + 5, y: textContainerOrigin.y), withAttributes: [.font: font!, .foregroundColor: NSColor(C.sub).withAlphaComponent(0.8)])
        }
        override func insertNewline(_ s: Any?) {
            if NSApp.currentEvent?.modifierFlags.isDisjoint(with: [.shift, .option]) == false { super.insertNewline(s); return }   // ⇧↩ 换行
            if owner?.key(.enter) != true { super.insertNewline(s) }
        }
        override func moveUp(_ s: Any?) { if owner?.key(.up) != true { super.moveUp(s) } }
        override func moveDown(_ s: Any?) { if owner?.key(.down) != true { super.moveDown(s) } }
        override func insertTab(_ s: Any?) { if owner?.key(.tab) != true { window?.selectNextKeyView(s) } }
        override func paste(_ s: Any?) { pasteAsPlainText(s) }
    }
    final class Memory: NSObject, NSTextViewDelegate {
        var focus = 0
        let undo = UndoManager()
        func undoManager(for view: NSTextView) -> UndoManager? { undo }
    }
    func makeCoordinator() -> Memory { Memory() }
    func makeNSView(context: Context) -> NSScrollView {
        let t = Box(usingTextLayoutManager: false), s = NSScrollView()
        t.markedTextAttributes = [.underlineStyle: NSUnderlineStyle.single.rawValue, .underlineColor: NSColor(C.sub)]; t.font = .systemFont(ofSize: 13); t.isRichText = false; t.allowsUndo = true; t.drawsBackground = false; t.focusRingType = .none
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false; t.isAutomaticTextReplacementEnabled = false
        t.textContainerInset = NSSize(width: 0, height: Self.pad); t.textContainer?.lineFragmentPadding = 0; t.textContainer?.widthTracksTextView = true
        t.isVerticallyResizable = true; t.autoresizingMask = .width; t.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        t.delegate = context.coordinator
        for n in [Notification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange] {
            NotificationCenter.default.addObserver(forName: n, object: context.coordinator.undo, queue: nil) { [weak t] _ in MainActor.assumeIsolated { if let t { t.owner?.text = t.string; t.measure() } } }
        }
        let clip = Clip(); clip.drawsBackground = false; s.contentView = clip
        s.documentView = t; s.drawsBackground = false; s.hasVerticalScroller = false; s.verticalScrollElasticity = .none
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        guard let t = s.documentView as? Box else { return }
        t.owner = self; t.isEditable = enabled; t.textColor = NSColor(C.fg); t.insertionPointColor = .controlAccentColor; t.setAccessibilityPlaceholderValue(hint)
        if !t.hasMarkedText(), t.string != text { t.string = text; context.coordinator.undo.removeAllActions(); t.setSelectedRange(NSRange(location: text.utf16.count, length: 0)); t.measure() }
        t.needsDisplay = true
        if context.coordinator.focus != focus { context.coordinator.focus = focus; Task { try? await Task.sleep(for: .milliseconds(60)); t.window?.makeFirstResponder(t) } }
    }
}

/// 斜杠命令
enum Slash: String, CaseIterable {
    case compact, clear
    var what: String { switch self { case .compact: "压缩上下文"; case .clear: "清空当前对话，保留聊天记录" } }
    static func match(_ t: String) -> [Slash] { t.hasPrefix("/") && !t.contains(where: \.isWhitespace) ? allCases.filter { ("/" + $0.rawValue).hasPrefix(t.lowercased()) } : [] }
}
struct SlashMenu: View {
    let items: [Slash], at: Int, run: (Slash) -> Void
    var body: some View {
        VStack(spacing: 2) {
            ForEach(Array(items.enumerated()), id: \.element) { i, c in
                Button { run(c) } label: {
                    HStack(spacing: 12) { Text("/" + c.rawValue).font(F.code(13)); Text(c.what).foregroundStyle(C.sub); Spacer(minLength: 0) }.padding(.horizontal, 12).frame(height: Size.outer).row(i == at, radius: 12)
                }.buttonStyle(.plain)
            }
        }.padding(6).frost(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
