import SwiftUI

/// 外层滚动区的情况，拖到上下边时用来慢慢滚
struct ScrollPort { let y: CGFloat, visible: CGFloat, room: CGFloat, go: (CGFloat) -> Void }

/// 按住就能上下换位的一列，手感和顶部标签一样：过程中只移动画面，松手落定才改顺序
struct ReorderColumn<Row: View>: View {
    let ids: [UUID]
    var spacing: CGFloat = 0
    var enabled = true
    var port: ScrollPort? = nil
    let move: (Int, Int) -> Void
    @ViewBuilder let row: (UUID) -> Row
    @State private var heights: [UUID: CGFloat] = [:]
    @State private var drag: UUID?
    @State private var dy: CGFloat = 0
    @State private var pull: CGFloat = 0
    @State private var startY: CGFloat = 0
    @State private var target = 0
    @State private var over: CGFloat = 0
    @State private var settle: Int?
    @State private var pusher: Task<Void, Never>?

    private func h(_ i: Int) -> CGFloat { (heights[ids[i]] ?? 30) + spacing }
    private func sum(_ r: Range<Int>) -> CGFloat { r.reduce(0) { $0 + h($1) } }
    private func shift(_ i: Int) -> CGFloat {
        guard let drag, let from = ids.firstIndex(of: drag), i != from else { return 0 }
        if from < i, i <= target { return -h(from) }
        if target <= i, i < from { return h(from) }
        return 0
    }
    private func place() {
        guard let drag, settle == nil, let from = ids.firstIndex(of: drag) else { return }
        let home = sum(0..<from), mine = h(from) - spacing, want = home + pull + (port?.y ?? 0) - startY
        var lo: CGFloat = 0, hi = max(sum(0..<ids.count) - spacing - mine, 0)
        if let p = port { lo = max(lo, p.y); hi = max(min(hi, p.y + p.visible - mine), lo) }
        let y = min(max(want, lo), hi)
        over = want - y; dy = y - home + over / (1 + abs(over) / 12) * 0.5
        var t = from, acc: CGFloat = 0; let d = y - home
        if d > 0 { for j in (from + 1)..<max(ids.count, from + 1) { if d > acc + h(j) / 2 { t = j }; acc += h(j) } }
        else { for j in stride(from: from - 1, through: 0, by: -1) { if -d > acc + h(j) / 2 { t = j }; acc += h(j) } }
        if t != target { target = t }
    }
    private func commit() {
        guard let to = settle else { return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            if let drag, let from = ids.firstIndex(of: drag), from != to { move(from, to) }
            settle = nil; drag = nil; dy = 0; over = 0
        }
    }
    private func gesture(_ id: UUID) -> some Gesture {
        DragGesture(minimumDistance: 5, coordinateSpace: .global).onChanged { v in
            commit()
            guard let from = ids.firstIndex(of: id) else { return }
            if drag != id { drag = id; target = from; startY = port?.y ?? 0 }
            pull = v.translation.height; place()
        }.onEnded { _ in
            guard let from = ids.firstIndex(of: id), drag == id else { drag = nil; dy = 0; return }
            let to = min(target, ids.count - 1), end = to > from ? sum((from + 1)..<(to + 1)) : -sum(to..<from)
            settle = to
            withAnimation(.spring(duration: 0.25, bounce: 0.2)) { dy = end } completion: { commit() }
        }
    }
    var body: some View {
        VStack(spacing: spacing) {
            ForEach(Array(ids.enumerated()), id: \.element) { i, id in
                let me = drag == id
                row(id)
                    .background { if me { RoundedRectangle(cornerRadius: 7, style: .continuous).fill(C.panel).shadow(color: .black.opacity(0.3), radius: 8, y: 3) } }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { heights[id] = $0 }
                    .scaleEffect(me ? 1.03 : 1).animation(.spring(duration: 0.28, bounce: 0.4), value: me)
                    .offset(y: shift(i)).animation(drag == nil ? nil : .spring(duration: 0.32, bounce: 0.22), value: target)
                    .offset(y: me ? dy : 0).zIndex(me ? 1 : 0)
                    .highPriorityGesture(gesture(id), including: enabled ? .all : .subviews)
            }
        }
        .onChange(of: port?.y) { place() }
        .onChange(of: drag) {   // 拖过头并且那边还有内容时，慢慢滚过去
            pusher?.cancel(); guard drag != nil else { return }
            pusher = Task { while !Task.isCancelled { nudge(); try? await Task.sleep(for: .milliseconds(16)) } }
        }
        .onChange(of: step) { if let p = port, drag != nil, settle == nil, abs(over) > 10 {
            let v = min(1 + (abs(over) - 10) / 12, 7) * (over < 0 ? -1 : 1), y = min(max(p.y + v, 0), p.room)
            if abs(y - p.y) > 0.1 { p.go(y) }
        } }
    }
    @State private var step = 0
    private func nudge() { step &+= 1 }
}
