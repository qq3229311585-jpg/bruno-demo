import SwiftUI

// AI 出字效果，和 Bruno 中文版一致（bruno-zh 的 AiChatSidebar/Typewriter）：
// 匀速放字，不随积压加快；汉字带着橙色浮上来，其他字淡入；末尾一条闪烁的竖线

@MainActor final class Typist: ObservableObject {
    static let speed = 18.0   // 每秒几个字
    private(set) var parts: [Part] = [], done = false
    private(set) var text: [Character] = []   // 正在出的这一段
    @Published private(set) var at = 0        // 出到第几段
    @Published private(set) var shown = 0     // 这一段出了几个字
    private(set) var births: [Date] = []      // 最近出现的字各是什么时候出来的
    private var carry = 0.0
    private var lastPart: Bool { at >= parts.count - 1 }
    private var isCard: Bool { parts.indices.contains(at) && parts[at].kind == "card" }
    private var goal: Int { isCard ? cardBlocks(String(text)).count : text.count }   // 卡片按零件数算，不按字数
    private var lastStep = Date.distantPast
    var active: Bool { !done || !lastPart || shown < goal }
    var tail: Bool { births.last.map { Date().timeIntervalSince($0) < 0.5 } ?? false }

    func update(_ p: [Part], done: Bool) {
        objectWillChange.send()
        parts = p; self.done = done; at = min(at, max(p.count - 1, 0))
        text = p.isEmpty ? [] : Array(p[at].text); shown = min(shown, text.count)
    }
    /// 点了停下或接着问：剩下的直接放完
    func flush() { done = true; at = max(parts.count - 1, 0); text = Array(parts.last?.text ?? ""); shown = text.count; births = [] }
    /// 跟着界面走：面板收起时停住，再打开从原处接着放
    func run() async {
        var last = Date()
        while !Task.isCancelled, active || tail {
            try? await Task.sleep(for: .milliseconds(16))
            let now = Date(); carry += Self.speed * min(now.timeIntervalSince(last), 1); last = now
            let n = Int(carry); carry -= Double(n)
            if isCard {   // 卡片：零件一个一个出，和出字差不多的节奏
                if shown < goal { if now.timeIntervalSince(lastStep) > 0.28 { shown += 1; lastStep = now; births = [now] } }
                else if !lastPart, now.timeIntervalSince(lastStep) > 0.34 { at += 1; text = Array(parts[at].text); shown = 0; births = [] }
                carry = 0
            }
            else if shown < text.count, ["table", "rule"].contains(parts[at].kind ?? "") { births = [now]; shown = text.count }   // 表格整张出来
            else if shown < text.count {
                let a = min(n, text.count - shown)
                if a > 0 { births = Array((births + Array(repeating: now, count: a)).suffix(24)); shown += a }
            } else if !lastPart {   // 这一段的最后几个字落稳了，再开始下一段
                carry = 0
                if births.last.map({ now.timeIntervalSince($0) > 0.34 }) ?? true { at += 1; text = Array(parts[at].text); shown = 0; births = [] }
            } else { carry = 0 }
        }
    }
}

private struct Later: TextAttribute {}   // 已经收到、还没轮到显示的字：占好位置但不画

private struct Rise: TextRenderer {
    let births: [Date], now: Date, still: Bool
    var displayPadding: EdgeInsets { EdgeInsets(top: 8, leading: 2, bottom: 8, trailing: 6) }
    private func ease(_ p: Double) -> Double { 1 - pow(1 - min(max(p, 0), 1), 3) }
    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        let total = layout.reduce(0) { $0 + $1.reduce(0) { $0 + ($1[Later.self] == nil ? $1.count : 0) } }
        var i = 0, end: CGRect?
        for line in layout { for run in line where run[Later.self] == nil { for s in run {
            let back = total - 1 - i; i += 1
            end = s.typographicBounds.rect
            guard !still, back < births.count else { ctx.draw(s); continue }
            let b = s.typographicBounds, age = now.timeIntervalSince(births[births.count - 1 - back])
            var c = ctx
            if b.width > 11.5 {   // 汉字：浮上来，稍微冲过头再落稳
                let p = age / 0.34
                c.opacity = ease(p / 0.65)
                c.translateBy(x: 0, y: p < 0.65 ? 6 - 7.5 * ease(p / 0.65) : -1.5 * (1 - ease((p - 0.65) / 0.35)))
                if p < 1 {   // 橙色盖在字形上，慢慢退成正常颜色
                    c.draw(s, options: .disablesSubpixelQuantization)
                    c.opacity = ease(p / 0.65) * (1 - p)
                    c.clipToLayer { $0.draw(s, options: .disablesSubpixelQuantization) }
                    c.fill(Path(b.rect.insetBy(dx: -2, dy: -4)), with: .color(C.brand)); continue
                }
            } else { c.opacity = ease(age / 0.26) }
            c.draw(s, options: .disablesSubpixelQuantization)
        } } }
        if let e = end, now.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) < 0.5 {
            ctx.fill(Path(CGRect(x: e.maxX + 2, y: e.minY + 1, width: 2, height: e.height - 2)), with: .color(C.brand))
        }
    }
}

/// 高度跟着出字走：这一行出到百分之几，就多留出下一行的百分之几。
/// 所以外面的窗口是匀速长的，不抢在字前面，也不会一行一顿
private struct PacedHeight: ViewModifier {
    let seen: CGFloat, full: CGFloat, part: CGFloat, line: CGFloat   // 已出的高度、整段高度、这一行的进度、行高
    func body(content: Content) -> some View { content.frame(height: max(seen + min(part * line, max(full - seen, 0)), 1), alignment: .top) }
}

/// 正在出字的一段话。换行位置一开始就排好，不会出到一半又跳到下一行
struct TypingText: View {
    @ObservedObject var t: Typist
    var size: CGFloat = 13, weight: Font.Weight = .regular
    @State private var seenH: CGFloat = 0
    @State private var fullH: CGFloat = 0
    @State private var lineAt = 0     // 当前这一行从第几个字开始
    @State private var wide: CGFloat = 300
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        let (all, map) = styledMap(t.text[...], size: size, weight: weight), seen = map[min(t.shown, map.count - 1)]
        let cut = all.characters.index(all.startIndex, offsetBy: min(seen, all.characters.count))
        let text = Text("\(Text(AttributedString(all[..<cut])))\(Text(AttributedString(all[cut...])).customAttribute(Later()))")   // 多显示一个字才重排一次
        let used = t.text[min(lineAt, t.shown)..<t.shown].reduce(0.0) { $0 + (($1.unicodeScalars.first?.value ?? 0) > 0x2E80 ? 13 : 7.3) }
        TimelineView(.animation(minimumInterval: 1 / 60)) { tl in
            text.lineSpacing(4).textRenderer(Rise(births: t.births, now: tl.date, still: still)).fixedSize(horizontal: false, vertical: true)
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { fullH = $0.height }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wide = max($0, 1) }
        .background(alignment: .topLeading) {
            Text(AttributedString(all[..<cut])).lineSpacing(4).fixedSize(horizontal: false, vertical: true).hidden()
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { if $0 != seenH { seenH = $0; lineAt = max(t.shown - 1, 0) } }
        }
        .modifier(PacedHeight(seen: seenH, full: fullH, part: min(used / wide, 1), line: size + 7))
        .font(.system(size: size, weight: weight))
    }
}

/// 正在出的代码，框跟着代码一起长
struct TypingCode: View {
    @ObservedObject var t: Typist
    @State private var seenH: CGFloat = 0
    @State private var fullH: CGFloat = 0
    private func piece(_ s: ArraySlice<Character>) -> some View { Text(String(s)).font(F.code(12)).lineSpacing(4).fixedSize(horizontal: false, vertical: true) }
    var body: some View {
        let n = t.shown, start = t.text[0..<n].lastIndex(of: "\n").map { $0 + 1 } ?? 0, end = t.text[start...].firstIndex(of: "\n") ?? t.text.count
        piece(t.text[...]).hidden().onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullH = $0 }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .topLeading) { piece(t.text[0..<n]).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { seenH = $0 } }
            .modifier(PacedHeight(seen: seenH, full: fullH, part: CGFloat(n - start) / CGFloat(max(end - start, 1)), line: 19))
    }
}

/// 等回答时：小狗点头，旁边是流光的“想一下”和跳动的点
struct Waiting: View {
    let doing: String
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        HStack(spacing: 9) {
            NodDog(moving: true)
            TimelineView(.animation(minimumInterval: 1 / 60, paused: still)) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate, x = -1.44 + 2.64 * (t / 1.8).truncatingRemainder(dividingBy: 1)
                HStack(spacing: 0) {
                    Text(doing).foregroundStyle(still ? AnyShapeStyle(C.sub) : AnyShapeStyle(LinearGradient(stops: [.init(color: C.sub, location: 0.2), .init(color: C.fg, location: 0.38), .init(color: C.brand, location: 0.5), .init(color: C.fg, location: 0.62), .init(color: C.sub, location: 0.8)], startPoint: UnitPoint(x: x, y: 0.4), endPoint: UnitPoint(x: x + 2.2, y: 0.6))))
                    ForEach(0..<3, id: \.self) { i in
                        let p = ((t - Double(i) * 0.18) / 1.2).truncatingRemainder(dividingBy: 1), up = still ? 0 : p < 0.6 ? sin(p / 0.6 * .pi) : 0
                        Text(".").foregroundStyle(C.sub).opacity(0.4 + 0.6 * up).offset(y: -4 * up)
                    }
                }.fontWeight(.medium)
            }
        }.accessibilityElement(children: .ignore).accessibilityLabel(doing)
    }
}
struct NodDog: View {
    let moving: Bool
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 60, paused: still || !moving)) { tl in
            let s = still || !moving ? 0 : sin(tl.date.timeIntervalSinceReferenceDate * .pi / 0.36)
            ColorDog().rotationEffect(.degrees(7 * s), anchor: .bottom).offset(y: -1 - s)
        }.frame(height: 28)
    }
}
