import SwiftUI
import AppKit

/// 返回内容的文本构造和常量（纯函数，命令行测试直接用）
enum CodeText {
    static let font = NSFont(name: "JetBrains Mono", size: 13) ?? .monospacedSystemFont(ofSize: 13, weight: .regular)
    static let gutter: CGFloat = 38, padL: CGFloat = 54, padR: CGFloat = 14   // 行号 38 + 间隔 16 = 正文左边 54
    static let padTop: CGFloat = 56, padBottom: CGFloat = 120
    static let lineGap: CGFloat = 5   // 行间额外 5pt

    /// 缩进是真空格；返回正文和每行起点（UTF-16 偏移），行号靠起点对应
    static func string(_ lines: [JLine], font: NSFont, color: (Tok) -> NSColor, style: (Int) -> NSParagraphStyle) -> (NSAttributedString, [Int]) {
        let out = NSMutableAttributedString()
        var starts: [Int] = []
        starts.reserveCapacity(lines.count)
        for (i, l) in lines.enumerated() {
            starts.append(out.length)
            let s = NSMutableAttributedString(string: String(repeating: "  ", count: l.indent), attributes: [.font: font, .foregroundColor: color(.punct)])
            for (t, k) in l.parts { s.append(NSAttributedString(string: t, attributes: [.font: font, .foregroundColor: color(k)])) }
            if i < lines.count - 1 { s.append(NSAttributedString(string: "\n", attributes: [.font: font])) }
            s.addAttribute(.paragraphStyle, value: style(l.indent), range: NSRange(location: 0, length: s.length))
            out.append(s)
        }
        return (out, starts)
    }

    /// 续行缩进到该行缩进之后（按等宽字符宽度算）
    static func paragraph(indent: Int, charW: CGFloat) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.lineSpacing = lineGap
        p.headIndent = CGFloat(indent * 2) * charW
        return p
    }
}

/// 颜色在指定外观下解析成静态 NSColor，外观切换时重建
struct CodePalette {
    let fg: NSColor, key: NSColor, str: NSColor, num: NSColor, sub: NSColor
    init(_ app: NSAppearance) {
        var c: [NSColor] = []
        app.performAsCurrentDrawingAppearance { c = [NSColor(C.fg), NSColor(C.key), NSColor(C.str), NSColor(C.num), NSColor(C.sub)] }
        fg = c[0]; key = c[1]; str = c[2]; num = c[3]; sub = c[4]
    }
    func color(_ t: Tok) -> NSColor { switch t { case .key: key; case .str: str; case .num: num; case .punct: fg } }
}

/// 只读文本视图：左边 gutter 画行号（不进选区），正文可跨行选择
final class CodeTextView: NSTextView {
    var starts: [Int] = [], ids: [Int] = []
    var numAttrs: [NSAttributedString.Key: Any] = [:]
    var onAppearance: (() -> Void)?

    override func setFrameSize(_ s: NSSize) {
        super.setFrameSize(s)
        guard let tc = textContainer else { return }
        let w = max(0, s.width - CodeText.padL - CodeText.padR)
        if tc.containerSize.width != w { tc.containerSize = NSSize(width: w, height: CGFloat.greatestFiniteMagnitude) }
    }

    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); onAppearance?() }

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        guard !ids.isEmpty, let lm = layoutManager, let tc = textContainer else { return }
        let o = textContainerOrigin
        let r = NSRect(x: 0, y: dirtyRect.minY - o.y, width: tc.containerSize.width, height: dirtyRect.height)
        // 只画可见范围；一行折成多行时，行号只在第一段
        lm.enumerateLineFragments(forGlyphRange: lm.glyphRange(forBoundingRect: r, in: tc)) { rect, _, _, g, _ in
            guard let i = self.lineIndex(lm.characterIndexForGlyph(at: g.location)) else { return }
            let s = NSString(string: "\(self.ids[i])")
            s.draw(at: NSPoint(x: CodeText.gutter - s.size(withAttributes: self.numAttrs).width, y: rect.minY + o.y), withAttributes: self.numAttrs)
        }
    }

    private func lineIndex(_ c: Int) -> Int? {
        var lo = 0, hi = starts.count - 1
        while lo <= hi {
            let m = (lo + hi) / 2
            if starts[m] == c { return m }
            if starts[m] < c { lo = m + 1 } else { hi = m - 1 }
        }
        return nil
    }
}

/// 返回内容：NSTextView 包 TextKit 1，只在 key 或行数变化时重建正文
struct CodeView: NSViewRepresentable {
    let lines: [JLine]
    let key: String

    final class Coordinator {
        var key: String?, count = -1, lines: [JLine] = []
        weak var tv: CodeTextView?
        var storage: NSTextStorage?
        private var styles: [Int: NSParagraphStyle] = [:]
        private let charW = (" " as NSString).size(withAttributes: [.font: CodeText.font]).width

        func style(_ indent: Int) -> NSParagraphStyle {
            if let s = styles[indent] { return s }
            let s = CodeText.paragraph(indent: indent, charW: charW)
            styles[indent] = s
            return s
        }

        func rebuild(reset: Bool) {
            guard let tv else { return }
            let p = CodePalette(tv.effectiveAppearance)
            let (s, starts) = CodeText.string(lines, font: CodeText.font, color: p.color, style: { self.style($0) })
            tv.textStorage?.setAttributedString(s)
            tv.starts = starts
            tv.ids = lines.map(\.id)
            tv.numAttrs = [.font: CodeText.font, .foregroundColor: p.sub.withAlphaComponent(0.85)]
            if reset { tv.scroll(.zero) }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSScrollView {
        let c = context.coordinator
        let sv = NSScrollView()
        let tc = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        tc.widthTracksTextView = false
        tc.lineFragmentPadding = 0
        let lm = NSLayoutManager()
        lm.allowsNonContiguousLayout = true   // 大内容只排版可见部分
        let st = NSTextStorage()   // 存到 coordinator，防止提前释放
        st.addLayoutManager(lm)
        lm.addTextContainer(tc)
        c.storage = st
        let tv = CodeTextView(frame: .zero, textContainer: tc)
        tv.isEditable = false
        tv.isSelectable = true
        tv.drawsBackground = false
        tv.isVerticallyResizable = true
        tv.isHorizontallyResizable = false
        tv.autoresizingMask = [NSView.AutoresizingMask.width]
        tv.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        tv.textContainerInset = NSSize(width: CodeText.padL, height: CodeText.padTop)
        tv.isAutomaticQuoteSubstitutionEnabled = false
        tv.isAutomaticDashSubstitutionEnabled = false
        tv.isAutomaticTextReplacementEnabled = false
        tv.isAutomaticSpellingCorrectionEnabled = false
        tv.isContinuousSpellCheckingEnabled = false
        tv.isAutomaticLinkDetectionEnabled = false
        tv.isAutomaticDataDetectionEnabled = false
        tv.smartInsertDeleteEnabled = false
        tv.allowsUndo = false
        sv.drawsBackground = false
        sv.hasVerticalScroller = false   // 滚动条隐藏，触控板照常滚
        sv.hasHorizontalScroller = false
        sv.automaticallyAdjustsContentInsets = false
        sv.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: CodeText.padBottom, right: 0)
        sv.documentView = tv
        c.tv = tv
        tv.onAppearance = { [weak c] in c?.rebuild(reset: false) }
        return sv
    }

    func updateNSView(_ sv: NSScrollView, context: Context) {
        let c = context.coordinator
        guard c.key != key || c.count != lines.count else { return }
        c.key = key; c.count = lines.count; c.lines = lines
        c.rebuild(reset: true)
    }
}
